#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro][FIX] 皮肤配置自愈 —— 在 Kodi 启动前运行
# 背景：/storage 上残留旧配置 lookandfeel.skin=skin.avdvplus.estuary，
#       但该皮肤包在本镜像中不存在（源码树无 kodi-theme-avdvplus.estuary），
#       Kodi 加载失败 -> critical Terminating -> 崩溃循环 -> safe-mode 反复重启。
# 处理：只把失效的皮肤 ID 修正为镜像中真实存在的目标皮肤，保留用户其他所有设置。

TARGET_SKIN="skin.dunehd"
ADDONS_DIR="/usr/share/kodi/addons"
# [Aurora4Pro][裁剪] skin.estuary 已移除，不再作为 fallback。
# 自研 skin.dunehd 一定随镜像打包；若缺失则不做降级（保留原值），避免指向不存在的皮肤。
FALLBACK_SKIN=""

# 从 guisettings.xml 读取当前皮肤值（兼容属性式 value="..." 和标签式 >value<）
get_skin() {
  sed -n 's:.*<setting[^>]*id="lookandfeel.skin"[^>]*value="\([^"]*\)".*:\1:p' "$1" | head -1
}

heal_file() {
  f="$1"
  [ -f "$f" ] || return 0

  cur=$(get_skin "$f")
  [ -n "$cur" ] || return 0

  # 皮肤已存在于镜像，无需处理
  [ -d "$ADDONS_DIR/$cur" ] && return 0

  # 皮肤不存在：只替换 value 字段，保留该文件其余全部设置
  cp -f "$f" "$f.skin-selfheal.bak" 2>/dev/null
  sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*value=\"\)[^\"]*\(\".*\):\1${TARGET_SKIN}\2:" "$f" 2>/dev/null
  sync
}

# 正常使用的用户配置
heal_file "/storage/.kodi/userdata/guisettings.xml"
# safe-mode 的失败配置副本（避免下次从 .kodi.FAILED 恢复回坏值）
heal_file "/storage/.kodi.FAILED/userdata/guisettings.xml"

# [Aurora4Pro] 8080 远程控制通道自愈：强制开启免密 webserver，
# 防止老用户 /storage 残留配置覆盖新镜像的 services.webserver 设置。
if [ -x /usr/bin/python3 ] && [ -f /usr/lib/libreelec/webserver-selfheal.py ]; then
  /usr/bin/python3 /usr/lib/libreelec/webserver-selfheal.py >/dev/null 2>&1
fi

exit 0
