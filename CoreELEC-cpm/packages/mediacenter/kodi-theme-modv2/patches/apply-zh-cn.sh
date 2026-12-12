#!/bin/sh
# [R32] Estuary MOD V2 简体中文汉化补丁一键重放（幂等）
# 用途：升级皮肤/汉化包后若中文丢失，重放本补丁恢复 R32 汉化状态。
# 说明：R32 起 DuneHD 增强功能已从皮肤移到独立插件 script.dune-control，
#   皮肤不再有 31802-31808 label 和播放信息面板只读展示区，故本脚本
#   只负责汉化补丁，不再处理 GUI 展示（那些补丁已移除）。
# 从 CoreELEC-cpm 任意目录执行均可。
set -u

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SKIN_DIR=$(CDPATH= cd -- "$HERE/.." && pwd)
ZH="$SKIN_DIR/files/language/resource.language.zh_cn/strings.po"

apply_patch() {
  desc="$1"; target="$2"; patchfile="$3"; marker="$4"
  if grep -q "$marker" "$target" 2>/dev/null; then
    echo "[跳过] $desc 已是 R32 状态。"
    return 0
  fi
  if patch -p1 --dry-run --forward -d "$SKIN_DIR" < "$patchfile" >/dev/null 2>&1; then
    patch -p1 -d "$SKIN_DIR" < "$patchfile" && echo "[完成] $desc 已恢复。"
  else
    echo "[失败] $desc 补丁无法干净应用（文件结构已变化），请手动核对。" >&2
    return 1
  fi
}

rc=0
apply_patch "简体中文语言包" "$ZH" "$HERE/zh_cn-localization.patch" 'msgstr "VS10 引擎"' || rc=1
exit "$rc"
