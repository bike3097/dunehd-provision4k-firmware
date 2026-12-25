# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2009-2016 Stephan Raue (stephan@openelec.tv)
# Copyright (C) 2018-present Team CoreELEC (https://coreelec.org)

PKG_NAME="brcmfmac_sdio-firmware-aml"
PKG_VERSION="6470abe10f2f1f2623914ee19dde5f22201b2231"
PKG_SHA256="5e9674608f236205c8bbd7c1083e7cff35bce90218637826313b2cd93e3dea3a"
PKG_LICENSE="GPL"
PKG_SITE="https://ghfast.top/https://github.com/CoreELEC/brcmfmac_sdio-firmware-aml"
PKG_URL="https://ghfast.top/https://github.com/CoreELEC/brcmfmac_sdio-firmware-aml/archive/$PKG_VERSION.tar.gz"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="Firmware for brcm bluetooth chips used in some Amlogic based devices."

makeinstall_target() {
  DESTDIR=$INSTALL FWDIR=$INSTALL/$(get_kernel_overlay_dir) make install

  # [Aurora4Pro][R42] WiFi 国家码 DE -> CN。
  #   上游 CoreELEC brcmfmac_sdio-firmware-aml(6470abe) 的 pcie/config.txt 硬编码
  #   ccode=DE / country_list=DE:DE/0；cmdline 的 androidboot.wificountrycode=CN
  #   不会被 dhd 驱动读取，实际生效的是 config.txt 的 DE（真机 dmesg 已证实
  #   "dhd_conf_read_country : ccode = DE"）。DE 与 CN 在 2.4G 信道 1-13 一致，
  #   但 5GHz/DFS 与国内 5.8G(149-165) 规则不同，可能导致部分国内路由器 5G
  #   信道扫不到/连不上。本机型号级绑定仅 4Pro（中国大陆 CN），统一改为 CN。
  #   只改 pcie/config.txt 的国家码三行，不动其它配置；回滚=去掉这段。
  CFG="$INSTALL/$(get_full_firmware_dir)/brcm/pcie/config.txt"
  if [ -f "$CFG" ]; then
    sed -i \
      -e 's/^ccode=.*/ccode=CN/' \
      -e 's/^regrev=.*/regrev=0/' \
      -e 's/^country_list=.*/country_list=CN:CN\/0/' \
      "$CFG"
    # [Aurora4Pro][R251] WiFi 稳定性：关闭 PCIe ASPM/L1SS（避免 BCM43752
    #   链路省电状态导致的高延迟/掉流），并将 DHD DPC 线程固定在 CPU1
    #   （CPU1 由 smp-affinity.sh 隔离给 WiFi，不再挂 vdec/CEC/pre_di）。
    #   dhd_dpc_prio=0 必须走 modprobe options（创建线程的时机早于 config.txt
    #   解析），这里只放 attach 之后的运行时参数。
    for kv in 'dpc_cpucore=1' 'l1ss=0' 'aspm=0'; do
      key=${kv%%=*}
      grep -q "^${key}=" "$CFG" || echo "$kv" >> "$CFG"
    done
  fi

  cd $INSTALL/$(get_full_firmware_dir)/brcm

  # [Aurora4Pro] 蓝牙 HCD 升级到极光 4Pro 原厂专用版：
  #   原厂 (2021, 73K): "BCM43752A2 UART 37.4MHz Ampak AP6275P dLNA [Version 1000.1000]"
  #   CE 通用 (58K):     "BCM43752A2 UART 37.4MHz Ampak AP6275P sLNA iLNA [Version 0021.0023]"
  # 本机为 4Pro dLNA 天线设计，原厂 HCD 与之匹配。该 Amlogic-ng 构建已型号级绑定
  # （SUBDEVICES=""，仅 4Pro），故按 DEVICE 条件覆盖。原 CE 版另存为 .ce-default 备份，
  # 不参与下面的 *.hcd 符号链接循环；如需回退，拷回覆盖 BCM4362A2.hcd 即可。
  # 注意：仅在文件已存在时备份/覆盖，避免影响未提供该 HCD 的其他平台。
  if [ "${DEVICE:-}" = "Amlogic-ng" ] && [ -f BCM4362A2.hcd ] && [ -f "${PKG_DIR}/files/BCM4362A2.hcd" ]; then
    cp -f BCM4362A2.hcd BCM4362A2.hcd.ce-default
    cp -f ${PKG_DIR}/files/BCM4362A2.hcd BCM4362A2.hcd
  fi

  for f in *.hcd; do
    ln -sr $f $(grep --text -o 'BCM[24]\S*' $f).hcd 2>/dev/null || true
    ln -sr $f $(grep --text -o 'BCM[24]\S*' $f | cut -c4-).hcd 2>/dev/null || true
    ln -sr $f $(echo $f | sed -r 's/[^.]*/\U&/') 2>/dev/null || true
  done
  ln -sr bcm4335_V0343.0353.hcd bcm4335a0.hcd 2>/dev/null || true
  ln -sr bcm4335_V0343.0353.hcd BCM4335A0.hcd 2>/dev/null || true
  # [Aurora4Pro][R90] 蓝牙 HCD 查找路径修复（真 bug，非优化）：
  #   bluez 在 /etc/firmware 处建了指向 /usr/lib/firmware 的软链，而 hciattach
  #   的 bcm43xx 分支只在 /etc/firmware、/lib/firmware 的**顶层**按 "BCM<chip>.hcd"
  #   找补丁；本包却把 .hcd 全部装在 .../firmware/brcm/ 子目录里。结果每次开机
  #   都打印 "Searching for patch: BCM4362A2.hcd / Patch not found, continue anyway"，
  #   R42 为 4Pro dLNA 天线换上的原厂专用 HCD 从未真正加载（实机自检里
  #   "hci0 已注册但 MAC 读回为空" 即此症状）。在固件根目录补一层同名软链即可命中。
  #   ⚠ 代价：该补丁 73,745 B，走 115200 上传约 6.4s。若实测开机明显变慢且不用
  #   蓝牙，删掉下面这个 for 循环三行即可完整回滚（其余改动不受影响）。
  for h in BCM*.hcd; do
    ln -sf brcm/$h "$INSTALL/$(get_full_firmware_dir)/$h" 2>/dev/null || true
  done
}
