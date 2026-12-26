# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro][R18] 自研画质/设备功能脚本集（系统级工具，非 Kodi addon）
# ---------------------------------------------------------------------------
# R17 为"回归官方设置插件"移除了整个 script.dune-settings（含其设置 UI）。
# R18 按用户要求"保留官方 UI、把功能补齐"，把这些自研引擎脚本作为独立系统
# 工具补回，装到 /usr/lib/coreelec/，供 shell / Kodi / 未来遥控器调用：
#   dv-tune.sh          Dolby Vision 调校（amdolby_vision 可写节点）
#   vs10-engine.sh      VS10 转换决策引擎（复刻 cpm AMLUtils）
#   vxp-engine.sh       VXP 画质档位（软件近似）
#   aipq-engine.sh      AI PQ 画质档位（对齐 Dune APK 语义）
#   ess-hw-detect.sh    ESS DAC / FIP 前面板探测
#   device-fingerprint.sh  设备指纹采集（efuse/SN/CID/MAC）
#   device-guard.sh     设备绑定软门禁（校验失败只记日志，不锁机；R51 加 dtb model 白名单）
#   dune-rollback.sh    配置级一键回滚（R51：dovi5 off/loose + restore，不刷机，需 --confirm）
#   audio-hotplug.py    HDMI 热插拔后音频透传策略实时重算（R51：JSON-RPC 推送，udev 触发）
#   dune-selftest.sh    真机自检
#   legacy-addons-stale-cleanup  启动前清理旧 Emby/FastVFS/旧自研 addon 与系统预装 addon 的用户目录旧副本
# 不注册任何 Kodi addon、不改 addon-manifest.xml、不提供设置界面入口，
# 因此与官方 service.coreelec.settings（DuneHD 品牌化 UI）完全解耦。
PKG_NAME="dune-features"
PKG_VERSION="1.0.13"
PKG_ARCH="any"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SECTION="script"
PKG_SHORTDESC="Dune HD video/device feature engines (system scripts)"
PKG_LONGDESC="System-level Dune HD feature scripts: DV tuning, VS10 conversion, VXP/AI-PQ picture presets, hardware detection, device fingerprint and soft guard."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  local DEST="${INSTALL}/usr/lib/coreelec"
  mkdir -p "${DEST}"
  cp -PR "${PKG_DIR}/scripts/." "${DEST}/"
  chmod 755 "${DEST}"/*.sh "${DEST}"/*.py "${DEST}/legacy-addons-stale-cleanup"

  # device-guard 软门禁服务（默认启用，观察模式不阻断）
  # audio-hotplug.service 无 [Install]，仅由 udev 拉起，不会被 enable
  mkdir -p "${INSTALL}/usr/lib/systemd/system"
  cp "${PKG_DIR}/system.d/"*.service "${INSTALL}/usr/lib/systemd/system/"

  # [R51] HDMI 热插拔音频重算 udev 规则（尽力而为通道，记日志供真机核验）
  mkdir -p "${INSTALL}/usr/lib/udev/rules.d"
  cp "${PKG_DIR}/udev.d/"*.rules "${INSTALL}/usr/lib/udev/rules.d/"
}

post_install() {
  enable_service device-guard.service
  # [R78] PPPoE 备用拨号服务：未配置/禁用时 --run 直接退出，不影响普通网络
  enable_service pppoe.service
  # [R239] 开机恢复 AI PQ / VXP 持久化画质档位（内核节点重启回默认）
  enable_service picture-preset-restore.service
}
