# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] TCA6507 三通道 LED 灯条驱动加载包
# ------------------------------------------------------------------
# 背景：腾讯极光 4Pro (A4111 / S905X4-J / sc2) 板载 TI TCA6507 (I2C 0x45)
#       驱动 RGB 灯条。原方案依赖 bxy 预编译 leds-tca6507.ko（绑定 4.9.269
#       的 vermagic 与 CONFIG 组合），内核稍有变动即失效。
#
# 本包改用内核主线源码 drivers/leds/leds-tca6507.c 编译的模块
#   （linux.aarch64.conf: CONFIG_LEDS_TCA6507=m），ABI 与本内核天然一致，
#   随内核升级自动重建，无需外部预编译二进制。
#
# 设备树节点已存在于 sc2_s905x4_tencent_aurora4pro.dtb:
#   tca6507@45 { compatible = "ti,tca6507"; led-blue@2 (default-on); ... }
#   主线驱动用 of_device_id "ti,tca6507" 自动 probe；默认蓝色由 DTB 的
#   linux,default-trigger="default-on" + CONFIG_LEDS_TRIGGER_DEFAULT_ON=y 提供。
#
# 模块加载：沿用 CoreELEC 标准机制 systemd-modules-load 读取
#   /usr/lib/modules-load.d/*.conf（与 amlvideodri.conf 同款），Kodi 启动前完成。
#   在其他 Amlogic-ng 机型上模块可正常加载但无匹配设备树节点，probe 静默跳过，
#   无警告。该包仅挂到 Amlogic-ng 设备集。

PKG_NAME="aurora4pro-led"
PKG_VERSION="1.0"
PKG_ARCH="any"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://github.com/torvalds/linux"
PKG_DEPENDS_TARGET="linux"
PKG_SHORTDESC="Aurora 4Pro TCA6507 RGB strip LED driver autoload"
PKG_LONGDESC="Autoload the mainline-kernel-built TCA6507 LED driver (CONFIG_LEDS_TCA6507=m) for the Tencent Aurora 4Pro RGB strip. Replaces the bxy precompiled .ko."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/modules-load.d
  cp ${PKG_DIR}/modules-load.d/aurora4pro-led.conf ${INSTALL}/usr/lib/modules-load.d/
}
