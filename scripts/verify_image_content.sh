#!/usr/bin/env bash
# 最终 system 镜像内容深度回读校验（皮肤/设置插件/DTB/画面/无 CoreELEC 品牌残留）
set -uo pipefail
BUILD="/home/builder/build-ng213"
SYS="$(ls -t "$BUILD"/target/*.system 2>/dev/null | head -1)"

echo "==================== 镜像内容深度校验 $(date '+%F %T') ===================="
echo "镜像: $SYS"
[ -z "$SYS" ] && { echo "无 .system 镜像"; exit 1; }

echo "--- 1) 皮肤（应仅 skin.dunehd，无内置 Estuary） ---"
unsquashfs -l "$SYS" 2>/dev/null | grep -oE "addons/skin\.[a-zA-Z0-9.]+" | sort -u

echo "--- 2) 设置插件 script.dune-settings ---"
unsquashfs -l "$SYS" 2>/dev/null | grep -oE "addons/script\.dune-settings(/[^ ]*)?" | head -5
cnt=$(unsquashfs -l "$SYS" 2>/dev/null | grep -c "addons/script.dune-settings/")
echo "  dune-settings 文件数: $cnt"

echo "--- 3) 内置皮肤残留检查 ---"
est=$(unsquashfs -l "$SYS" 2>/dev/null | grep -cE "addons/skin\.(estuary|avdvplus)")
echo "  内置皮肤文件数: $est (应为 0)"

echo "--- 3b) 官方设置插件残留（应 0） ---"
oset=$(unsquashfs -l "$SYS" 2>/dev/null | grep -icE "service\.(coreelec|libreelec)\.settings")
echo "  官方设置插件文件数: $oset (应为 0)"
echo "--- 3c) addon-manifest（不应含官方设置/皮肤，应含 dune-settings） ---"
unsquashfs -cat "$SYS" usr/share/kodi/system/addon-manifest.xml 2>/dev/null | grep -oE "<addon>(service\.(coreelec|libreelec)\.settings|skin\.(estuary|avdvplus\.estuary)|script\.dune-settings)</addon>" | sort -u
echo "--- 3d) 迁移的系统服务（backup-restore / factory-reset） ---"
unsquashfs -l "$SYS" 2>/dev/null | grep -oE "usr/lib/coreelec/(backup-restore|factory-reset)|systemd/system/(backup-restore|factory-reset)\.(service|target)" | sort -u

echo "--- 4) device_trees DTB（应仅 sc2_s905x4*） ---"
unsquashfs -l "$SYS" 2>/dev/null | grep -oE "device_trees/[a-z0-9_.-]+\.dtb" | sort -u
echo "  DTB 总数: $(unsquashfs -l "$SYS" 2>/dev/null | grep -cE "device_trees/.*\.dtb")"

echo "--- 5) 默认皮肤配置 ---"
unsquashfs -l "$SYS" 2>/dev/null | grep -oE "guisettings.xml" | head -1

echo "==================== 校验结束 ===================="
