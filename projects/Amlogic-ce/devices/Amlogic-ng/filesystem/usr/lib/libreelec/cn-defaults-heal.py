#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro R64/R72] 国内操作习惯默认值一次性迁移
#
# 背景：编译期 /usr/share/kodi/config/guisettings.xml 的默认值只对全新 /storage 生效；
#       老用户 /storage/.kodi/userdata/guisettings.xml 里已经写死了旧值（例如
#       locale.country="Beijing (12h)"、audiooutput.guisoundmode=1、bluray.playerregion=1），
#       Kodi 不会回头读系统默认，升级镜像后这些"反操作"依旧存在。
#
# 语义分两档，刻意不同：
#
#   R64 偏好项（无条件覆盖一次）：24 小时制、关按键音、蓝光 C 区。
#     这三项即使老用户改过，也按国内口径收敛一次，然后落标记永不再动。
#
#   R72 语言项（只改"没动过"的）：界面语言 -> resource.language.zh_cn，
#     字体 -> Default（bluray 自带 fzltdhk.ttf 覆盖简中）。
#     语言和字体是最强的个人偏好，绝不能覆盖用户手选过的值，所以只用
#     Kodi 自己写的 default="true" 属性做判据 —— Kodi 每次落盘都会标记
#     "这一项还是默认值"，一旦用户改过，该属性就消失。只改带 default="true"
#     的项，等于"只帮没设过的人设"，用户手选的英文/自定义字体一律不碰。
#
# 依据（实机 guisettings 取证 + 皮肤源码 + 国内社区共识，详见
# docs/fix/R64_CN_UX_DEFAULTS.md 与 docs/fix/R72_CN_LANGUAGE_DEFAULT.md）：
#   1) locale.use24hourclock：zh_cn 语言包把 country 默认成 "Beijing (12h)"，
#      国内用户普遍 24 小时制；该键优先级高于 country 串。
#   2) audiooutput.guisoundmode：CoreELEC 默认 1（每次按键都响），国内教程标配是关掉。
#   3) bluray.playerregion：默认 1 = A 区（美洲/日韩港台），国行影碟是 C 区，改 3。
#      放全区碟不受影响；用户若主要看海外 A 区正版碟，可在 Kodi 界面改回 1。
#   4) locale.language：语言 addon 的 id，不是显示名。语言只翻 UI 文案。
#   5) lookandfeel.font：bluray 皮肤自带 fonts/fzltdhk.ttf（简中全字库），字体集 id 只有
#      Default / Arial based / Arial / Noto（无 "Arial Unicode MS"），全部 unicode=true 用
#      fzltdhk.ttf；Default 即含完整中文，不需外挂字体。顺序仍是先字体后语言。

import os
import re
import sys

# 一次性标记：存在即跳过。放 /storage/.config 而非 /storage/.kodi，避免被"重置 Kodi 配置"清掉。
# 两个标记各自独立：R72 是后加的，不能复用 R64 的标记，否则已经升过 R64 的机器永远不会跑语言迁移；
# 也不能共用一个标记，否则 R72 重跑会把用户后来改回的 12 小时制又翻成 24 小时制。
MARKER_R64 = "/storage/.config/.cn-defaults-r64-applied"
MARKER_R72 = "/storage/.config/.cn-defaults-r72-language-applied"

# 与 webserver-selfheal.py 保持同一批目标文件（含 kodi-data RAM 盘持久化副本）
TARGETS = [
    "/storage/.kodi/userdata/guisettings.xml",
    "/storage/.kodi.FAILED/userdata/guisettings.xml",
    "/storage/.kodi-data.persist/config/guisettings.xml",
]

# R64：无条件收敛一次
DESIRED_R64 = {
    # 24 小时制（true/false；regional 表示跟随 country 串）
    "locale.use24hourclock": "true",
    # GUI 按键音：0=Never 1=Always
    "audiooutput.guisoundmode": "0",
    "audiooutput.guisoundvolume": "0",
    # 蓝光区码：1=A 2=B 3=C
    "bluray.playerregion": "3",
}

# R72：只改用户没动过的项（带 default="true"）
DESIRED_R72 = {
    "locale.language": "resource.language.zh_cn",
    "lookandfeel.font": "Default",
}

# setting id 前缀 -> guisettings 段名，用于节点缺失时就近补齐
GROUP_OF = {
    "locale.": "locale",
    "audiooutput.": "audiooutput",
    "bluray.": "bluray",
    "lookandfeel.": "lookandfeel",
}
FALLBACK_GROUP = "misc"

# 单个 <setting .../> 或 <setting ...>值</setting> 的完整标签
TAG_TMPL = r'<setting\b[^>]*\bid="%s"[^>]*(?:/>|>[^<]*</setting>)'


def _rewrite_tag(match, value, only_if_default):
    """把匹配到的 <setting> 标签改成目标值。

    only_if_default=True 时，只处理带 default="true" 的标签（= 用户没动过），
    并在改写时去掉该属性（因为改写后它就不再是默认值了，留着会让
    下一次判断误以为还没改过）。
    """
    tag = match.group(0)
    if only_if_default:
        if 'default="true"' not in tag:
            return tag
        tag = re.sub(r'\s+default="true"', "", tag, count=1)
    if 'value="' in tag:
        return re.sub(r'\bvalue="[^"]*"', 'value="%s"' % value, tag, count=1)
    if tag.rstrip().endswith("/>"):
        # 自闭合且没有 value 属性（如 <setting id="X" default="true" />）：
        # 直接补 value，否则正则落到文本式分支匹配失败，迁移静默失效。
        return re.sub(r"\s*/>$", ' value="%s" />' % value, tag.rstrip(), count=1)
    return re.sub(r">[^<]*</setting>$", ">%s</setting>" % value, tag, count=1)


def heal(path, desired, only_if_default=False):
    if not os.path.isfile(path):
        return False
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        return False

    orig = text
    present = set()

    # 情形1+2：属性式 <setting id="X" value="Y" /> 与文本式 <setting id="X">Y</setting>
    # 合并成一次遍历：按整标签匹配，天然覆盖两种写法，also 便于检查 default 属性。
    for sid, val in desired.items():
        pat = re.compile(TAG_TMPL % re.escape(sid))
        m = pat.search(text)
        if not m:
            continue
        present.add(sid)
        new_tag = _rewrite_tag(m, val, only_if_default)
        if new_tag != m.group(0):
            text = text[: m.start()] + new_tag + text[m.end() :]

    # 情形3：节点缺失 -> 按前缀分组补齐（组存在则插在组开头，否则新建组）
    missing = [sid for sid in desired if sid not in present]
    if missing:
        buckets = {}
        for sid in missing:
            group = next((g for p, g in GROUP_OF.items() if sid.startswith(p)), FALLBACK_GROUP)
            buckets.setdefault(group, []).append(sid)
        for group, ids in buckets.items():
            chunk = "".join(f'    <setting id="{sid}" value="{desired[sid]}" />\n' for sid in ids)
            if f"<{group}>" in text:
                text = text.replace(f"<{group}>", f"<{group}>\n" + chunk, 1)
            elif "</settings>" in text:
                text = text.replace(
                    "</settings>", f"  <{group}>\n" + chunk + f"  </{group}>\n</settings>", 1
                )
            else:
                return False  # 结构异常，不动，避免破坏文件

    if text == orig:
        return True

    try:
        with open(path + ".cn-defaults-heal.bak", "w", encoding="utf-8") as fh:
            fh.write(orig)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.sync()
    except OSError:
        return False
    return True


def _run_phase(marker, desired, only_if_default, label):
    if os.path.exists(marker):
        return 0, False
    touched = False
    for target in TARGETS:
        if heal(target, desired, only_if_default):
            touched = True
    # 一个目标文件都没写（全新机器由编译期模板负责），也落标记，避免每次开机空转
    try:
        os.makedirs(os.path.dirname(marker), exist_ok=True)
        with open(marker, "w", encoding="utf-8") as fh:
            fh.write(
                label
                + ": "
                + ",".join(f"{k}={v}" for k, v in desired.items())
                + f" (touched={touched}, only_if_default={only_if_default})\n"
            )
    except OSError as exc:
        # 别静默退出：调用方是 skin-selfheal.sh，只看到退出码 1 无从查起。
        # /storage 不存在（容器/开发机）或只读时都走这里，设备上正常不会有。
        sys.stderr.write(f"cn-defaults-heal: 无法写入标记 {marker}: {exc}\n")
        return 1, touched
    return 0, touched


def main():
    rc1, _ = _run_phase(MARKER_R64, DESIRED_R64, False, "R64 国内默认值已应用")
    rc2, _ = _run_phase(MARKER_R72, DESIRED_R72, True, "R72 中文界面默认值已应用")
    return rc1 or rc2


if __name__ == "__main__":
    sys.exit(main())
