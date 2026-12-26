#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro][FIX] 皮肤配置自愈 —— 在 Kodi 启动前运行
# 背景：/storage 上残留旧配置 lookandfeel.skin=skin.avdvplus.estuary，
#       但该皮肤包在本镜像中不存在（源码树无 kodi-theme-avdvplus.estuary），
#       Kodi 加载失败 -> critical Terminating -> 崩溃循环 -> safe-mode 反复重启。
# 处理：只把失效的皮肤 ID 修正为镜像中真实存在的目标皮肤，保留用户其他所有设置。

TARGET_SKIN="skin.bluray"
ADDONS_DIR="/usr/share/kodi/addons"
# [Aurora4Pro][R93/beta30] skin.bluray 随镜像打包（kodi-theme-bluray）；若缺失则不做降级（保留原值），
# 避免指向不存在的皮肤。modv2/dunehd 已删除。

# [R57 审计] 全脚本原先零日志，cp/sed 错误全部 2>/dev/null 吞掉，是否真正修复
# 无法诊断。新增结构化日志到独立文件，失败分支也留痕；日志本身失败绝不影响自愈主流程。
LOG_DIR=/storage/.kodi/temp
LOG_FILE="$LOG_DIR/skin-selfheal.log"
log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$LOG_FILE" 2>/dev/null
  return 0
}
mkdir -p "$LOG_DIR" 2>/dev/null
# 简单轮转，最多保留一份 .old
if [ -f "$LOG_FILE" ]; then
  lines=$(wc -l < "$LOG_FILE" 2>/dev/null | tr -d ' ')
  case "$lines" in ''|*[!0-9]*) lines=0 ;; esac
  [ "$lines" -gt 200 ] && mv -f "$LOG_FILE" "$LOG_FILE.old" 2>/dev/null
fi
log "=== skin-selfheal start: target=$TARGET_SKIN ==="

# 从 guisettings.xml 读取当前皮肤值（兼容属性式 value="..." 和标签式 >value<）
get_skin() {
  v=$(sed -n 's:.*<setting[^>]*id="lookandfeel.skin"[^>]*value="\([^"]*\)".*:\1:p' "$1" | head -1)
  [ -n "$v" ] || v=$(sed -n 's:.*<setting[^>]*id="lookandfeel.skin"[^>]*>\([^<]*\)</setting>.*:\1:p' "$1" | head -1)
  echo "$v"
}

heal_file() {
  f="$1"
  [ -f "$f" ] || { log "skip: not a file: $f"; return 0; }
  # 目标皮肤不在镜像里时绝不改写：否则会把可用配置指向一个不存在的皮肤
  [ -d "$ADDONS_DIR/$TARGET_SKIN" ] || {
    log "WARN: target $TARGET_SKIN absent in $ADDONS_DIR; leaving $f untouched"
    return 0
  }

  cur=$(get_skin "$f")

  # 配置里没有皮肤值也算坏值：Kodi 会回退到 settings.xml 的 default。
  # source default 已在编译期修为 skin.bluray，但用户残留配置里若为空/失效仍要纠正。
  if [ -z "$cur" ]; then
    # 只在文件确实含 lookandfeel.skin 但解析不到时介入，避免误改无关文件
    grep -q 'lookandfeel.skin' "$f" || { log "skip: no skin key: $f"; return 0; }
    # 只处理成对标签/属性式空值/缺 value 的自闭合标签；不破坏 XML 结构。
    cp -f "$f" "$f.skin-selfheal.bak" 2>/dev/null
    sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*value=\"\)[^\"]*\(\".*\):\1${TARGET_SKIN}\2:" "$f" 2>/dev/null
    sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*\)\(/>\):\1 value=\"${TARGET_SKIN}\" \2:" "$f" 2>/dev/null
    sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*>\)\([^<]*\)\(</setting>.*\):\1${TARGET_SKIN}\3:" "$f" 2>/dev/null
    sync
    log "heal(empty): $f -> $TARGET_SKIN"
    return 0
  fi

  # 皮肤已存在于镜像，无需处理
  if [ -d "$ADDONS_DIR/$cur" ]; then
    log "ok: $f skin=$cur (present in image)"
    return 0
  fi

  # 皮肤不存在：只替换 value 字段，保留该文件其余全部设置
  cp -f "$f" "$f.skin-selfheal.bak" 2>/dev/null
  sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*value=\"\)[^\"]*\(\".*\):\1${TARGET_SKIN}\2:" "$f" 2>/dev/null
  sed -i "s:\(<setting[^>]*id=\"lookandfeel.skin\"[^>]*>\)\([^<]*\)\(</setting>.*\):\1${TARGET_SKIN}\3:" "$f" 2>/dev/null
  sync
  log "heal(invalid): $f skin '$cur' -> $TARGET_SKIN"
}

# [R261] 修复 CAddon[skin.bluray]: failed to load addon settings 噪声：
# 开机早期若皮肤 settings.xml 被并发写坏/截断（含空文件/半截 XML），TinyXML 直接
# 返回加载失败。启动前做轻量完整性校验；坏文件改名留存后删除，让 Kodi 下次保存
# 时按当前皮肤默认值重建，绝不带着半截 XML 进入桌面。合法文件原样保留。
heal_skin_settings() {
  f="$1"
  [ -f "$f" ] || return 0
  valid=0
  if command -v python3 >/dev/null 2>&1; then
    if python3 -c 'import sys,xml.etree.ElementTree as E; E.parse(sys.argv[1])' "$f" >/dev/null 2>&1; then
      valid=1
    fi
  else
    # busybox fallback：至少要求首尾标签成对且非空
    if grep -q '<settings>' "$f" 2>/dev/null && grep -q '</settings>' "$f" 2>/dev/null; then
      valid=1
    fi
  fi
  [ "$valid" = 1 ] && { log "ok: skin settings valid: $f"; return 0; }
  ts=$(date '+%Y%m%d%H%M%S' 2>/dev/null)
  cp -f "$f" "$f.skin-selfheal.bad-$ts" 2>/dev/null
  rm -f "$f" 2>/dev/null
  sync
  log "WARN: invalid skin settings quarantined: $f -> $f.skin-selfheal.bad-$ts"
}
heal_skin_settings "/storage/.kodi/userdata/addon_data/skin.bluray/settings.xml"
heal_skin_settings "/storage/.kodi.FAILED/userdata/addon_data/skin.bluray/settings.xml"

# 正常使用的用户配置
heal_file "/storage/.kodi/userdata/guisettings.xml"
# safe-mode 的失败配置副本（避免下次从 .kodi.FAILED 恢复回坏值）
heal_file "/storage/.kodi.FAILED/userdata/guisettings.xml"
# kodi-data-ram 持久化侧的配置副本（RAM 盘脚本会读它决定皮肤）
heal_file "/storage/.kodi-data.persist/config/guisettings.xml"

# 开机自愈：调用 webserver-selfheal.py（R137 起默认开启 8080 + 认证 + kodi/kodi；
# 用户改过的凭据/关闭选择保留，并按 aud_cap 自动切换音频透传）。本脚本仅记录调用结果供诊断。
if [ -x /usr/bin/python3 ] && [ -f /usr/lib/libreelec/webserver-selfheal.py ]; then
  if /usr/bin/python3 /usr/lib/libreelec/webserver-selfheal.py >/dev/null 2>&1; then
    log "ok: webserver-selfheal.py completed"
  else
    log "WARN: webserver-selfheal.py returned non-zero"
  fi
else
  log "WARN: webserver-selfheal.py or python3 missing, skipped"
fi

# [R143/R152/R195] 国内操作习惯与中文界面默认值自愈：
#   首次迁移统一落 R143 标记，此后每次开机仅补齐缺失节点或 Kodi 标记 default 的项；
#   用户显式改过的设置保持不变。行为说明见 cn-defaults-heal.py 与 docs/fix/R143_DIALOG_PROGRESS_AND_DEFAULTS.md。
if [ -x /usr/bin/python3 ] && [ -f /usr/lib/libreelec/cn-defaults-heal.py ]; then
  if /usr/bin/python3 /usr/lib/libreelec/cn-defaults-heal.py >/dev/null 2>&1; then
    log "ok: cn-defaults-heal.py completed"
  else
    log "WARN: cn-defaults-heal.py returned non-zero"
  fi
else
  log "WARN: cn-defaults-heal.py or python3 missing, skipped"
fi

log "=== skin-selfheal done ==="
exit 0
