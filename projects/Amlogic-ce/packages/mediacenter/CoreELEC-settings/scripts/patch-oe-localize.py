#!/usr/bin/env python3
"""[R24] Patch CoreELEC-settings oe.py::_() 的向导期本地化分支。

问题根因（真机 kodi-1.log）：
  - 「关于」点击后 openConfigurationWindow() 调用 __(code)（即 oe.py 的 _()）；
  - 开机首次向导未完成时 wizard_completed != "True"，走 else 分支：
        curLang = read_setting("system", "language")   # 例如 "zh_CN"
        lang_file = .../resources/language/<curLang>/strings.po
    - 但插件语言目录名是 "resource.language.zh_cn"（带前缀），且值是 zh_CN，
      两者对不上 -> open(lang_file) 抛 FileNotFoundError；
  - 该异常被 openConfigurationWindow() 的 `except Exception` 静默吞掉 ->
    设置窗口根本没打开 -> 用户看到「点关于没反应」。
  - 真机第二次点击（22:08:57）成功，是因为期间装了 zh_cn 语言包/向导完成，
    wizard_completed == "True" 走了 getLocalizedString 分支，证明根因就是这条路径。

修法：
  1) 把 else 分支整段包进 try/except，任何异常都回退 __addon__.getLocalizedString(code)，
     绝不再因本地化文件缺失导致窗口打不开；
  2) 语言目录名兼容 resource.language.<locale> / <locale> / zh_CN<->zh_cn 三种写法，
     尽量正确读到中文；实在读不到也有 getLocalizedString 兜底（Kodi 已加载中文语言包）。
  不改插件其它任何代码，不新增依赖。
"""

import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: patch-oe-localize.py <path-to-oe.py>", file=sys.stderr)
        return 2
    p = Path(sys.argv[1])
    if not p.is_file():
        print(f"oe.py not found: {p}", file=sys.stderr)
        return 2
    text = p.read_text(encoding="utf-8")

    if "R24_LOCALIZE_PATCHED" in text:
        print("[R24] oe.py::_() already patched, skip")
        return 0

    old = """def _(code):
    wizardComp = read_setting('coreelec', 'wizard_completed')
    if wizardComp == "True":
        codeNew = __addon__.getLocalizedString(code)
    else:
        curLang = read_setting("system", "language")
        if curLang is not None:
            lang_file = os.path.join(__cwd__, 'resources', 'language', str(curLang), 'strings.po')
            with open(lang_file, encoding='utf-8') as fp:
                contents = fp.read().split('\\n\\n')
                for strings in contents:
                    if str(code) in strings:
                        subString = strings.split('msgstr ')[1]
                        subStringClean = re.sub('"', '', subString)
                        codeNew = subStringClean
                        break
                    else:
                        codeNew = __addon__.getLocalizedString(code)
        else:
            codeNew = __addon__.getLocalizedString(code)
    return codeNew"""

    if old not in text:
        print("[R24] WARNING: oe.py::_() exact block not found, patch skipped", file=sys.stderr)
        return 1

    new = '''def _(code):  # R24_LOCALIZE_PATCHED
    """[R24] 本地化：任何异常都回退 Kodi getLocalizedString，绝不因语言文件缺失阻断窗口。"""
    try:
        codeNew = __addon__.getLocalizedString(code)
        wizardComp = read_setting('coreelec', 'wizard_completed')
        if wizardComp != "True":
            curLang = read_setting("system", "language")
            if curLang is not None:
                curLang = str(curLang)
                # 目录名兼容 resource.language.<locale>/<locale>，值 zh_CN<->zh_cn
                candidates = [curLang]
                if curLang.startswith("resource.language."):
                    candidates.append(curLang.split(".", 2)[-1])
                else:
                    candidates.append("resource.language." + curLang)
                if "_" in curLang:
                    candidates.append(curLang.replace("_c", "_C").replace("zh_CN", "zh_cn"))
                lang_dir = None
                lang_base = os.path.join(__cwd__, 'resources', 'language')
                for cand in dict.fromkeys(candidates):
                    if os.path.isfile(os.path.join(lang_base, cand, 'strings.po')):
                        lang_dir = cand
                        break
                if lang_dir is not None:
                    lang_file = os.path.join(lang_base, lang_dir, 'strings.po')
                    with open(lang_file, encoding='utf-8') as fp:
                        for strings in fp.read().split('\\n\\n'):
                            if 'msgctxt' in strings and ('#%s' % code) in strings:
                                if 'msgstr ' in strings:
                                    codeNew = re.sub('"', '', strings.split('msgstr ')[1]).strip()
                                    break
        return codeNew
    except Exception:
        # 关键兜底：本地化失败不能影响设置窗口打开（原版因此被静默吞异常 -> 点击无反应）
        try:
            return __addon__.getLocalizedString(code)
        except Exception:
            return str(code)'''

    p.write_text(text.replace(old, new, 1), encoding="utf-8")
    print("[R24] oe.py::_() patched OK (try/except fallback + language dir variants)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
