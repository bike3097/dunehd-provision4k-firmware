#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro R64/R72/R143] 国内操作习惯默认值迁移 + 每次开机未改动项自愈
#
# 背景：编译期 /usr/share/kodi/config/guisettings.xml 的默认值只对全新 /storage 生效；
#       老用户 /storage/.kodi/userdata/guisettings.xml 里已经写死了旧值（例如
#       locale.country="Beijing (12h)"、audiooutput.guisoundmode=1、bluray.playerregion=1），
#       Kodi 不会回头读系统默认，升级镜像后这些"反操作"依旧存在。
#
# 【R143 修复：旧标记导致重刷后英文/按键音永远不修】
#   旧版把 R64/R72 做成"标记存在就永久 return"：只要 /storage 保留过旧标记，
#   即使后来 Kodi 重建了 guisettings（或上次迁移实际没改到目标值），脚本也永远跳过。
#   实机重刷后仍然默认英文 + 按键音就是命中该路径。
#   本版改为：
#     1) R143 迁移标记不存在时，对所有目标文件强制收敛一次（兼容所有旧标记/旧值），
#        写完 R143 标记后永不再强制，用户之后手改的语言/按键音等会被尊重；
#     2) 此后每次开机仍然执行 default_only 自愈：只处理缺失节点或 Kodi 自己标记
#        default="true"（= 用户从未改过）的项，用户显式改过的非默认值一律不碰。
#   这样 /storage 保留、Kodi 重置、guisettings 由 .kodi.FAILED 恢复等场景都能自愈。
#
# 语义：
#   R64 偏好项：24 小时制、关按键音、蓝光 C 区。
#   R72 语言项：界面语言 -> resource.language.zh_cn，字体 -> Default（bluray 自带 fzltdhk.ttf 覆盖简中）。
#   [R151] 恢复 Kodi 原生缓存默认 filecache.buffermode=4（远程/网络文件系统均缓存）：
#     - 本地 NAS（SMB/NFS）观看依赖 Kodi CFileCache 正常缓冲；
#     - 内置 FastVFS 已在 Kodi File.cpp 做逐 URL 双重缓存检测，命中 FastVFS 的
#       HTTP/HTTPS/DAV/WebDAV 视频自动旁路 CFileCache，不会叠两层；
#     - 用户若仍想全局关闭 Kodi 缓存，可自行把 filecache.buffermode 改成 3，
#       后续开机按 default-only 自愈会保留该手动值；
#     - OTA 旧设备曾被 R145 强制写成 3，R151 首次启动一次性迁回 4，之后不再强制。
#   依据见 docs/fix/R64_CN_UX_DEFAULTS.md、R72_CN_LANGUAGE_DEFAULT.md、
#   R143_DEFAULTS_HEAL.md、R151_CACHE_DEFAULT_AND_FASTVFS_BYPASS.md

import os
import re
import sys

# 旧标记仅作历史兼容/诊断，不再作为跳过条件（R143）。
MARKER_R64 = "/storage/.config/.cn-defaults-r64-applied"
MARKER_R72 = "/storage/.config/.cn-defaults-r72-language-applied"
# 新迁移标记：不存在 -> 强制收敛一次；存在 -> 每次开机只做 default_only 自愈。
MARKER_SELFHEAL_V2 = "/storage/.config/.cn-defaults-r143-selfheal-v2"
# R151 一次性迁移标记：把 R145 强制写入的 filecache.buffermode=3 迁回 4；之后尊重用户手改。
MARKER_R151_CACHE_DEFAULT = "/storage/.config/.cn-defaults-r151-cache-default"

# 与 webserver-selfheal.py 保持同一批目标文件（含 kodi-data RAM 盘持久化副本）
TARGETS = [
    "/storage/.kodi/userdata/guisettings.xml",
    "/storage/.kodi.FAILED/userdata/guisettings.xml",
    "/storage/.kodi-data.persist/config/guisettings.xml",
]

# R64：国内操作习惯。0=Never 关 GUI 按键音；guisoundvolume 也归零做双保险。
DESIRED_R64 = {
    "locale.use24hourclock": "true",
    "audiooutput.guisoundmode": "0",
    "audiooutput.guisoundvolume": "0",
    "bluray.playerregion": "3",
}

# R72：中文界面与皮肤自带中文字体
DESIRED_R72 = {
    "locale.language": "resource.language.zh_cn",
    "lookandfeel.font": "Default",
}

# R151：默认恢复 Kodi 原生远程缓存（buffermode=4），NAS 走原生 CFileCache；
# FastVFS 视频 URL 在 Kodi File::Open 按 URL 自动旁路 CFileCache，不修改此全局偏好。
DESIRED_R151 = {
    "filecache.buffermode": "4",
}

DESIRED_ALL = {}
DESIRED_ALL.update(DESIRED_R64)
DESIRED_ALL.update(DESIRED_R72)
DESIRED_ALL.update(DESIRED_R151)

# setting id 前缀 -> guisettings 段名，用于节点缺失时就近补齐
GROUP_OF = {
    "locale.": "locale",
    "audiooutput.": "audiooutput",
    "bluray.": "bluray",
    "lookandfeel.": "lookandfeel",
    "filecache.": "filecache",
}
FALLBACK_GROUP = "misc"

# 单个 <setting .../> 或 <setting ...>值</setting> 的完整标签
TAG_TMPL = r'<setting\b[^>]*\bid="%s"[^>]*(?:/>|>[^<]*</setting>)'


def _root_path(path):
    """测试可用 CN_DEFAULTS_ROOT 重定向 /storage，设备上为空。"""
    root = os.environ.get("CN_DEFAULTS_ROOT", "")
    if not root:
        return path
    return root.rstrip("/") + path


def _rewrite_tag(match, value, only_if_default):
    """把匹配到的 <setting> 标签改成目标值。

    only_if_default=True 时，只处理带 default="true" 的标签（= 用户没动过），
    并在改写时去掉该属性（改写后它就不再是默认值，留着会让下一次判断误以为还没改过）。
    """
    tag = match.group(0)
    if only_if_default and 'default="true"' not in tag:
        return tag
    if 'value="' in tag:
        new_tag = re.sub(r'\bvalue="[^"]*"', 'value="%s"' % value, tag, count=1)
    elif tag.rstrip().endswith("/>"):
        new_tag = re.sub(r"\s*/>$", ' value="%s" />' % value, tag.rstrip(), count=1)
    else:
        new_tag = re.sub(r">[^<]*</setting>$", ">%s</setting>" % value, tag, count=1)
    new_tag = re.sub(r'\s+default="true"', "", new_tag, count=1)
    return new_tag


def heal(path, desired, only_if_default=False):
    """返回 (ok, changed)。ok=False 表示文件结构异常或写入失败。"""
    if not os.path.isfile(path):
        return True, False
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        return False, False

    orig = text
    present = set()

    for sid, val in desired.items():
        pat = re.compile(TAG_TMPL % re.escape(sid))
        m = pat.search(text)
        if not m:
            continue
        present.add(sid)
        new_tag = _rewrite_tag(m, val, only_if_default)
        if new_tag != m.group(0):
            text = text[: m.start()] + new_tag + text[m.end() :]

    missing = [sid for sid in desired if sid not in present]
    # 节点缺失说明该配置项从未落盘，无论哪一档都属于"用户没设过"，补上目标值。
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
                return False, False

    if text == orig:
        return True, False

    try:
        with open(path + ".cn-defaults-heal.bak", "w", encoding="utf-8") as fh:
            fh.write(orig)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.sync()
    except OSError:
        return False, False
    return True, True


def _apply_all(only_if_default):
    ok = True
    changed = []
    desired = dict(DESIRED_ALL)
    for target in TARGETS:
        t_ok, t_changed = heal(_root_path(target), desired, only_if_default)
        ok = ok and t_ok
        if t_changed:
            changed.append(target)
    return ok, changed


def _migrate_forced_buffermode_file(path):
    """仅把旧 R145 强制写入的 buffermode=3 改回 4，保留其他值与 default 属性。"""
    if not os.path.isfile(path):
        return True, False
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        return False, False

    pat = re.compile(TAG_TMPL % re.escape("filecache.buffermode"))
    m = pat.search(text)
    if not m:
        return True, False
    tag = m.group(0)
    vm = re.search(r'\bvalue="([^"]*)"', tag)
    if vm:
        if vm.group(1) != "3":
            return True, False
        new_tag = tag[: vm.start(1)] + "4" + tag[vm.end(1) :]
    else:
        inner = re.sub(r"^<setting\b[^>]*>|</setting>$", "", tag).strip()
        if inner != "3":
            return True, False
        new_tag = re.sub(r">[^<]*</setting>$", ">4</setting>", tag, count=1)

    new_text = text[: m.start()] + new_tag + text[m.end() :]
    try:
        with open(path + ".cn-defaults-heal.bak", "w", encoding="utf-8") as fh:
            fh.write(text)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(new_text)
        os.sync()
    except OSError:
        return False, False
    return True, True


def _migrate_old_forced_filecache():
    ok = True
    for target in TARGETS:
        t_ok, _ = _migrate_forced_buffermode_file(_root_path(target))
        ok = ok and t_ok
    return ok


def _write_marker(marker, text):
    try:
        marker = _root_path(marker)
        os.makedirs(os.path.dirname(marker), exist_ok=True)
        with open(marker, "w", encoding="utf-8") as fh:
            fh.write(text + "\n")
        return True
    except OSError as exc:
        sys.stderr.write(f"cn-defaults-heal: 无法写入标记 {marker}: {exc}\n")
        return False


def main():
    marker = _root_path(MARKER_SELFHEAL_V2)
    first_run = not os.path.exists(marker)

    if first_run:
        ok, changed = _apply_all(only_if_default=False)
        if not ok:
            return 1
        if not _write_marker(
            MARKER_SELFHEAL_V2,
            "R143 国内默认值迁移完成: "
            + ",".join(f"{k}={v}" for k, v in sorted(DESIRED_ALL.items()))
            + f" (changed={changed})",
        ):
            return 1

    # R151：旧设备曾在 R145/R81 被强制写成 buffermode=3，首次升级后一次性迁回 4。
    # 写出 R151 marker 后不再强改，用户手动设 3 会被后续 default-only 自愈保留。
    cache_marker = _root_path(MARKER_R151_CACHE_DEFAULT)
    if not os.path.exists(cache_marker):
        if not _migrate_old_forced_filecache():
            return 1
        if not _write_marker(
            MARKER_R151_CACHE_DEFAULT,
            "R151 Kodi 缓存默认值迁回 4；FastVFS 命中 URL 在 File::Open 自动旁路 CFileCache",
        ):
            return 1

    if first_run:
        return 0

    # 每次开机：只修用户从未改过的项（default="true" 或节点缺失）。
    ok, _changed = _apply_all(only_if_default=True)
    if not ok:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
