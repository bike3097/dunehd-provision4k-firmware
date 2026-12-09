#!/bin/sh
# [R31] Estuary MOD V2 汉化 + DuneHD 增强功能 GUI 补丁一键重放（幂等）
# 用途：升级皮肤/汉化包后若中文或自加功能界面丢失，重放本补丁恢复 R31 状态。
# 从 CoreELEC-cpm 任意目录执行均可。
set -u

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SKIN_DIR=$(CDPATH= cd -- "$HERE/.." && pwd)
ZH="$SKIN_DIR/files/language/resource.language.zh_cn/strings.po"
EN="$SKIN_DIR/files/language/resource.language.en_gb/strings.po"
XML="$SKIN_DIR/files/xml/DialogPlayerProcessInfo.xml"

apply_patch() {
  desc="$1"; target="$2"; patchfile="$3"; marker="$4"
  if grep -q "$marker" "$target" 2>/dev/null; then
    echo "[跳过] $desc 已是 R31 状态。"
    return 0
  fi
  if patch -p1 --dry-run -d "$SKIN_DIR" < "$patchfile" >/dev/null 2>&1; then
    patch -p1 -d "$SKIN_DIR" < "$patchfile" && echo "[完成] $desc 已恢复。"
  else
    echo "[失败] $desc 补丁无法干净应用（文件结构已变化），请手动核对。" >&2
    return 1
  fi
}

rc=0
apply_patch "简体中文语言包" "$ZH" "$HERE/zh_cn-localization.patch" 'msgstr "VS10 引擎"' || rc=1
apply_patch "英文 GUI label" "$EN" "$HERE/en_gb-gui-labels.patch" 'msgid "DuneHD Enhancements"' || rc=1
apply_patch "DuneHD 增强功能 GUI" "$XML" "$HERE/dune-features-gui.patch" 'R31.*DuneHD.*自加功能状态展示' || rc=1
exit "$rc"
