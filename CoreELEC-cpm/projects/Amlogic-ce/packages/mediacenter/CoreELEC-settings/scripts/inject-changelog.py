#!/usr/bin/env python3
"""[R43] 给 service.coreelec.settings 的 addon.xml 注入中英双语 changelog。

用法: inject-changelog.py <addon.xml路径>

背景: 上游 settings 插件 addon.xml 无 <changelog>，Kodi 插件详情页
      「更改日志」标签是一大片空白。Kodi 按 <changelog lang="xx"> 的
      lang 属性随系统语言自动切换，故补齐 en_GB + zh_CN 两条。

幂等: 已存在任意 <changelog 时直接退出，不重复注入。
"""
import sys


ENTRY_EN = (
    "[B]1.0.1R1 DuneHD[/B][CR][LF]"
    "- Dune HD Pro Vision 4K firmware configuration.[CR][LF]"
    "- Network, keyboard, language and remote access (Samba / SSH).[CR][LF]"
    "- Dolby Vision / HDR10+ / VS10 picture options and lossless audio passthrough.[CR][LF]"
    "- System information, maintenance and one-key log export."
)
ENTRY_ZH = (
    "[B]1.0.1R1 DuneHD[/B][CR][LF]"
    "- Dune HD Pro Vision 4K 固件设置。[CR][LF]"
    "- 网络、键盘、语言与远程访问（Samba / SSH）。[CR][LF]"
    "- 杜比视界 / HDR10+ / VS10 画质选项与无损音频透传。[CR][LF]"
    "- 系统信息、维护与一键日志导出。"
)


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: inject-changelog.py <addon.xml>", file=sys.stderr)
        return 2
    path = sys.argv[1]
    try:
        with open(path, "r", encoding="utf-8") as fh:
            text = fh.read()
    except OSError as exc:
        print(f"[R43][WARN] cannot read {path}: {exc}", file=sys.stderr)
        return 0  # 不阻断构建

    if "<changelog " in text or "<changelog>" in text:
        return 0  # 幂等：已有则不改

    lines = text.splitlines(keepends=True)
    out = []
    injected = False
    for line in lines:
        if (not injected) and "<platform" in line:
            indent = line[: len(line) - len(line.lstrip())]
            out.append(f'{indent}<changelog lang="en_GB">{ENTRY_EN}</changelog>\n')
            out.append(f'{indent}<changelog lang="zh_CN">{ENTRY_ZH}</changelog>\n')
            injected = True
        out.append(line)
    if not injected:
        print(f"[R43][WARN] no <platform> anchor in {path}, skip", file=sys.stderr)
        return 0
    with open(path, "w", encoding="utf-8") as fh:
        fh.write("".join(out))
    print(f"[R43] changelog injected into {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
