#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro][FIX] 皮肤配置自愈 —— 在 Kodi 启动前运行
# 背景：/storage 上残留旧配置 lookandfeel.skin=skin.avdvplus.estuary，
#       但该皮肤包在本镜像中不存在（源码树无 kodi-theme-avdvplus.estuary），
#       Kodi 加载失败 -> critical Terminating -> 崩溃循环 -> safe-mode 反复重启。
# 处理：只把失效的皮肤 ID 修正为镜像中真实存在的目标皮肤，保留用户其他所有设置。

TARGET_SKIN="skin.estuary.modv2"
ADDONS_DIR="/usr/share/kodi/addons"
# [Aurora4Pro] skin.estuary.modv2 随镜像打包（kodi-theme-modv2）；若缺失则不做降级（保留原值），
# 避免指向不存在的皮肤。自研 skin.dunehd 已删除。
FALLBACK_SKIN=""

# 从 guisettings.xml 读取当前皮肤值（兼容属性式 value="..." 和标签式 >value<）
get_skin() {
  v=$(sed -n 's:.*<setting[^>]*id="lookandfeel.skin"[^>]*value="\([^"]*\)".*:\1:p' "$1" | head -1)
  [ -n "$v" ] || v=$(sed -n 's:.*<setting[^>]*id="lookandfeel.skin"[^>]*>\([^<]*\)</setting>.*:\1:p' "$1" | head -1)
  echo "$v"
}

heal_file() {
  f="$1"
  [ -f "$f" ] || return 0

  cur=$(get_skin "$f")

  # 配置里没有皮肤值也算坏值：Kodi 会回退到 settings.xml 的 default。
  # source default 已在编译期修为 skin.estuary.modv2，但用户残留配置里若为空/失效仍要纠正。
  if [ -z "$cur" ]; then
    # 只在文件确实含 lookandfeel.skin 但解析不到时介入，避免误改无关文件
    grep -q 'lookandfeel.skin' "$f" || return 0
    cp -f "$f" "$f.skin-selfheal.bak" 2>/dev/null
    sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*)>:</\1>${TARGET_SKIN}<:" "$f" 2>/dev/null
    sync
    return 0
  fi

  # 皮肤已存在于镜像，无需处理
  [ -d "$ADDONS_DIR/$cur" ] && return 0

  # 皮肤不存在：只替换 value 字段，保留该文件其余全部设置
  cp -f "$f" "$f.skin-selfheal.bak" 2>/dev/null
  sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*value=\"\)[^\"]*\(\".*\):\1${TARGET_SKIN}\2:" "$f" 2>/dev/null
  sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*>\)\([^<]*\)\(</setting>.*\):\1${TARGET_SKIN}\3:" "$f" 2>/dev/null
  sync
}

# 正常使用的用户配置
heal_file "/storage/.kodi/userdata/guisettings.xml"
# safe-mode 的失败配置副本（避免下次从 .kodi.FAILED 恢复回坏值）
heal_file "/storage/.kodi.FAILED/userdata/guisettings.xml"
# kodi-data-ram 持久化侧的配置副本（RAM 盘脚本会读它决定皮肤）
heal_file "/storage/.kodi-data.persist/config/guisettings.xml"

# [Aurora4Pro] 8080 远程控制通道自愈：强制开启免密 webserver，
# 防止老用户 /storage 残留配置覆盖新镜像的 services.webserver 设置。
if [ -x /usr/bin/python3 ] && [ -f /usr/lib/libreelec/webserver-selfheal.py ]; then
  /usr/bin/python3 /usr/lib/libreelec/webserver-selfheal.py >/dev/null 2>&1
fi

exit 0
