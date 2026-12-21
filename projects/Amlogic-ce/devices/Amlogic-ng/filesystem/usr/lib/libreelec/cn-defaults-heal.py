#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro R64/R72/R143/R152/R195] 国内操作习惯默认值迁移 + 每次开机未改动项自愈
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
# 【R152 根因修复：guisettings 写了 Kodi 21 读不到的格式】
#   Kodi 21 CSettingsManager::LoadSetting() 只认两种格式：
#     v1: <category><subtag>value</subtag></category>
#     v2: <settings version="2"><setting id="category.setting">value</setting>…</settings>
#   旧模板/旧自愈写成 <locale><setting id="locale.language" value="..."/></locale>：
#   category 路径找的是 <language>（不是 <setting>），v2 只找根的直接子节点，
#   两路都匹配不到 -> Kodi 静默忽略这些值并回落英文/按键音开启等默认值；
#   同时 <general>/<resolutions>/<viewstates> 齐全，CSettings::Load 不报错，
#   所以日志看起来"配置加载成功"。本版统一通过 guisettings_v2.py 归一化为 v2 扁平格式，
#   每次启动在 kodi-config 复制模板之后再自愈一次，确保首次刷机也生效。
#   另外 bluray.playerregion 合法值只有 1(A)/2(B)/4(C)，旧值 3 是无效选项，
#   会导致 FromString 失败回退 A 区；本版改为 4，并自动纠正存量文件里的无效 3。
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
#   [R195] 蓝光碟片播放模式迁移：v5.1 真机 guisettings 保留 disc.playback=1（BD-J 菜单），
#     在 PCM-only TV 下走 BD-J 菜单选到无音轨 playlist / 占焦点导致 OSD 异常；新模板
#     默认 2（直接播放主电影）。本版对存量值 1 做一次性迁移到 2，并持续补缺失节点为 2；
#     用户手动选的 0（简单菜单）/1（菜单）在迁移后会被保留。
#   依据见 docs/fix/R64_CN_UX_DEFAULTS.md、R72_CN_LANGUAGE_DEFAULT.md、
#   R143_DIALOG_PROGRESS_AND_DEFAULTS.md、R151_CACHE_DEFAULT_AND_FASTVFS_BYPASS.md、
#   docs/fix/R195_logv51_review_and_fixes.md

from __future__ import annotations

import os
import sys
from xml.etree import ElementTree as ET

# Running as a script puts /usr/lib/libreelec on sys.path; when imported by a
# test harness with spec_from_file_location it may not be present yet.
_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import guisettings_v2 as gsv2  # noqa: E402

# 旧标记仅作历史兼容/诊断，不再作为跳过条件（R143）。
MARKER_R64 = "/storage/.config/.cn-defaults-r64-applied"
MARKER_R72 = "/storage/.config/.cn-defaults-r72-language-applied"
# 新迁移标记：不存在 -> 强制收敛一次；存在 -> 每次开机只做 default_only 自愈。
MARKER_SELFHEAL_V2 = "/storage/.config/.cn-defaults-r143-selfheal-v2"
# R151 一次性迁移标记：把 R145 强制写入的 filecache.buffermode=3 迁回 4；之后尊重用户手改。
MARKER_R151_CACHE_DEFAULT = "/storage/.config/.cn-defaults-r151-cache-default"
# R195 一次性迁移标记：把旧版 disc.playback=1 迁移为 2（直接播放主电影）；之后尊重用户手改。
MARKER_R195_DISC_PLAYBACK = "/storage/.config/.cn-defaults-r195-disc-playback"

# 与 webserver-selfheal.py 保持同一批目标文件（含 kodi-data RAM 盘持久化副本）
TARGETS = [
    "/storage/.kodi/userdata/guisettings.xml",
    "/storage/.kodi.FAILED/userdata/guisettings.xml",
    "/storage/.kodi-data.persist/config/guisettings.xml",
]

# R64：国内操作习惯。0=Never 关 GUI 按键音；guisoundvolume 也归零做双保险。
# bluray.playerregion: Kodi 21 只有 1(A)/2(B)/4(C) 三个合法选项，C 区编码就是 4。
DESIRED_R64 = {
    "locale.use24hourclock": "true",
    "audiooutput.guisoundmode": "0",
    "audiooutput.guisoundvolume": "0",
    "bluray.playerregion": "4",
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

DESIRED_ALL: dict[str, str] = {}
DESIRED_ALL.update(DESIRED_R64)
DESIRED_ALL.update(DESIRED_R72)
DESIRED_ALL.update(DESIRED_R151)

VALID_BLURAY_REGIONS = frozenset({"1", "2", "4"})


def _root_path(path: str) -> str:
    """测试可用 CN_DEFAULTS_ROOT 重定向 /storage，设备上为空。"""
    root = os.environ.get("CN_DEFAULTS_ROOT", "")
    if not root:
        return path
    return root.rstrip("/") + path


def heal(path: str, desired: dict[str, str], only_if_default: bool = False) -> tuple[bool, bool]:
    """返回 (ok, changed)。ok=False 表示文件结构异常或写入失败。"""
    if not os.path.isfile(path):
        return True, False
    try:
        _tree, root = gsv2.parse_file(path)
        changed = gsv2.normalize_root(root)
    except (OSError, ET.ParseError, ValueError):
        return False, False

    for sid, val in desired.items():
        if gsv2.set_setting(root, sid, val, only_if_default=only_if_default):
            changed = True

    # 存量旧模板/旧脚本可能写了非法区码 3（合法值只有 1/2/4，Kodi 会
    # FromString 失败并回落 A 区）。3 不是用户能在 GUI 选出的合法值，始终纠正。
    cur_region = gsv2.get_text(root, "bluray.playerregion")
    if cur_region is not None and cur_region not in VALID_BLURAY_REGIONS:
        if gsv2.set_setting(root, "bluray.playerregion", "4", only_if_default=False):
            changed = True

    if not changed:
        return True, False

    try:
        gsv2.save_settings(path, root, ".cn-defaults-heal.bak")
        os.sync()
    except (OSError, ValueError):
        return False, False
    return True, True


def _apply_all(only_if_default: bool) -> tuple[bool, list[str]]:
    ok = True
    changed: list[str] = []
    for target in TARGETS:
        t_ok, t_changed = heal(_root_path(target), DESIRED_ALL, only_if_default)
        ok = ok and t_ok
        if t_changed:
            changed.append(target)
    return ok, changed


def _migrate_forced_buffermode_file(path: str) -> tuple[bool, bool]:
    """仅把旧 R145 强制写入的 buffermode=3 改回 4，保留其他值与 default 属性。"""
    if not os.path.isfile(path):
        return True, False
    try:
        _tree, root = gsv2.parse_file(path)
        changed = gsv2.normalize_root(root)
    except (OSError, ET.ParseError, ValueError):
        return False, False

    if gsv2.get_text(root, "filecache.buffermode") == "3":
        if gsv2.set_setting(root, "filecache.buffermode", "4", only_if_default=False):
            changed = True

    if not changed:
        return True, False
    try:
        gsv2.save_settings(path, root, ".cn-defaults-heal.bak")
        os.sync()
    except (OSError, ValueError):
        return False, False
    return True, True


def _migrate_old_forced_filecache() -> bool:
    ok = True
    for target in TARGETS:
        t_ok, _ = _migrate_forced_buffermode_file(_root_path(target))
        ok = ok and t_ok
    return ok


def _migrate_disc_playback_file(path: str, legacy_one_to_two: bool) -> tuple[bool, bool]:
    """[R195] disc.playback 缺失补 2；一次性把旧值 1(BD-J 菜单) 迁到 2(主电影)。"""
    if not os.path.isfile(path):
        return True, False
    try:
        _tree, root = gsv2.parse_file(path)
        changed = gsv2.normalize_root(root)
    except (OSError, ET.ParseError, ValueError):
        return False, False

    cur = gsv2.get_text(root, "disc.playback")
    target = None
    if cur is None:
        target = "2"
    elif legacy_one_to_two and cur == "1":
        target = "2"
    if target is not None and gsv2.set_setting(
        root, "disc.playback", target, only_if_default=False
    ):
        changed = True

    if not changed:
        return True, False
    try:
        gsv2.save_settings(path, root, ".cn-defaults-heal.bak")
        os.sync()
    except (OSError, ValueError):
        return False, False
    return True, True


def _apply_disc_playback(legacy_one_to_two: bool) -> bool:
    ok = True
    for target in TARGETS:
        t_ok, _ = _migrate_disc_playback_file(_root_path(target), legacy_one_to_two)
        ok = ok and t_ok
    return ok


def _write_marker(marker: str, text: str) -> bool:
    try:
        marker = _root_path(marker)
        os.makedirs(os.path.dirname(marker), exist_ok=True)
        with open(marker, "w", encoding="utf-8") as fh:
            fh.write(text + "\n")
        return True
    except OSError as exc:
        sys.stderr.write(f"cn-defaults-heal: 无法写入标记 {marker}: {exc}\n")
        return False


def _has_any_target() -> bool:
    return any(os.path.isfile(_root_path(t)) for t in TARGETS)


def main() -> int:
    # [R152] 首次启动时 skin-selfheal.service 可能早于 kodi-config 复制模板运行；
    # 此时没有任何 guisettings.xml。不要提前写 marker（否则会烧掉一次性强收敛，
    # 且随后的 kodi-config 会复制新模板却不再触发强制迁移）。kodi-config 会在
    # 复制模板后再次调用本脚本，届时目标存在再收敛并落 marker。
    if not _has_any_target():
        return 0

    marker = _root_path(MARKER_SELFHEAL_V2)
    first_run = not os.path.exists(marker)

    if first_run:
        ok, changed = _apply_all(only_if_default=False)
        if not ok:
            return 1
        if not _write_marker(
            MARKER_SELFHEAL_V2,
            "R143/R152 国内默认值迁移完成: "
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

    # R195：旧用户 disc.playback=1（BD-J 菜单）一次性迁到 2（主电影）；之后用户手改 0/1 保留。
    # 每次启动仍会把缺失节点补为 2，避免 Kodi 回落旧默认 0（简单菜单）。
    disc_marker = _root_path(MARKER_R195_DISC_PLAYBACK)
    if not os.path.exists(disc_marker):
        if not _apply_disc_playback(legacy_one_to_two=True):
            return 1
        if not _write_marker(
            MARKER_R195_DISC_PLAYBACK,
            "R195 disc.playback=1 -> 2（主电影）；后续尊重用户手改 0/1，缺失节点补 2",
        ):
            return 1
    elif not _apply_disc_playback(legacy_one_to_two=False):
        return 1

    if first_run:
        return 0

    # 每次启动：只修用户从未改过的项（default="true" 或节点缺失）。
    ok, _changed = _apply_all(only_if_default=True)
    if not ok:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
