# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2018-present Team CoreELEC (https://coreelec.org)

PKG_NAME="CoreELEC-settings"
PKG_VERSION="5628110ccb65846ac82350920096b09bd6f5b2ad"
PKG_SHA256="9bc94cf0b8387becc5b855aec0cabad4068acb34f2e8f08f25fc64dae4c5be7f"
PKG_LICENSE="GPL"
PKG_SITE="https://coreelec.org"
# [R291] 兼容移植 bxy007/CoreELEC X10.6.1 的 settings 上游增量（已合入 R26/R0001 guard，
# 仅启用时检查更新、非 ASCII 更新通道加固、仅用配置 feed、取消超时 D-Bus 调用等）
PKG_URL="https://github.com/bxy007/service.coreelec.settings/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain Python3 connman dbussy"
PKG_LONGDESC="CoreELEC-settings: is a settings dialog for CoreELEC"

PKG_MAKE_OPTS_TARGET="DISTRONAME=${DISTRONAME} ADDON_VERSION=${ADDON_VERSION} ROOT_PASSWORD=${ROOT_PASSWORD}"

# [R17] 官方插件 Makefile 用 `cp textures/$(DISTRONAME)/*.{png,jpg}` 取 logo 素材，
# 但上游源码只随包附带 textures/CoreELEC/。本机 DISTRONAME=DuneHD，直接编译会因
# 找不到 textures/DuneHD/ 而失败（这正是当初弃用官方插件的原因之一）。
# 这里为 DISTRONAME 建软链接指向 CoreELEC 素材，既不改上游源码，又让品牌目录名对齐。
post_patch() {
  if [ -d "${PKG_BUILD}/textures/CoreELEC" ] && [ ! -e "${PKG_BUILD}/textures/${DISTRONAME}" ]; then
    ln -s CoreELEC "${PKG_BUILD}/textures/${DISTRONAME}"
  fi

  # [R24][修「关于」首次点击无反应] oe.py::_() 在向导未完成时用
  # read_setting("system","language") 拼 resources/language/<值>/strings.po，
  # 但语言目录名是 resource.language.zh_cn（带前缀）且值 zh_CN<->zh_cn 大小写不一致，
  # open 抛异常被 openConfigurationWindow 的 except 静默吞掉 -> 窗口打不开。
  # 真机 kodi-1.log：22:01:58 首次点击无窗口、22:08:57 装语言包/向导完成后点击成功。
  # patch 只改 _()：加 try/except 兜底（任何异常回退 getLocalizedString）+ 兼容目录名写法。
  if [ -f "${PKG_BUILD}/src/oe.py" ]; then
    python3 ${PKG_DIR}/scripts/patch-oe-localize.py "${PKG_BUILD}/src/oe.py" || \
      echo "[R24][WARN] oe.py patch failed, 关于点击修复未生效" >&2
  fi

  # [R26] 修「关于」点击无反应的真正根因：
  #   oe.py 模块导入时预创建的 winOeMain 在 Kodi 21 下 onInit 提前把 visible
  #   置 True，service.py 的 guard 因此永久判定「窗口已打开」而不调用
  #   openConfigurationWindow()。真机 kodi.log 16 次点击 0 次打开可证。
  #   同时修离线时 check_updates_v2 的 json.loads(None) TypeError。
  python3 ${PKG_DIR}/scripts/patch-r26-fixes.py \
    "${PKG_BUILD}/src/service.py" \
    "${PKG_BUILD}/src/oe.py" \
    "${PKG_BUILD}/src/resources/lib/modules/updates.py" || \
    echo "[R26][WARN] r26 fixes patch failed" >&2

  # [R158] 首次刷机向导 SSH/SMB 文字偏上：为 wizard XML 的 1406/1407 radiobutton
  # 补齐 font13_title / textcolor / aligny=center，避免文字落在按钮方框上沿或外部。
  if [ -f "${PKG_BUILD}/skins/Default/1080i/service-CoreELEC-Settings-wizard.xml" ]; then
    python3 ${PKG_DIR}/scripts/patch-r158-wizard-ui.py \
      "${PKG_BUILD}/skins/Default/1080i/service-CoreELEC-Settings-wizard.xml" || \
      echo "[R158][WARN] wizard ui patch failed" >&2

    # [R164] 首次刷机向导焦点失败：移除 button 1500/1501 依赖 Control.GetLabel 的动态 visible，
    # 避免 onInit 同帧 setFocusId(1500) 时控件被判不可见，遥控/界面无焦点形似死机。
    python3 ${PKG_DIR}/scripts/patch-r164-wizard-focus.py \
      "${PKG_BUILD}/skins/Default/1080i/service-CoreELEC-Settings-wizard.xml" || \
      echo "[R164][WARN] wizard focus patch failed" >&2
  fi

  # [R159] 上游源码审计修复：补齐 dbus Agent 的 ravel reply 形参（蓝牙配对/OBEX 授权
  # 触发时避免 NameError），并清理 oe.py/connman.py/system.py 的无效转义 SyntaxWarning。
  if [ -d "${PKG_BUILD}/src" ]; then
    python3 ${PKG_DIR}/scripts/patch-r159-upstream-audit.py "${PKG_BUILD}/src" || \
      echo "[R159][WARN] upstream audit patch failed" >&2
  fi

  # [R195] v5.1 日志：boot.hint 升级后长期保持 UPDATE，每次 Kodi 启动都会
  # 重复弹 DialogTextViewer 发布说明抢焦点（R192 真机已观察到 OSD 导航被占用）。
  # 在 service.py 展示发布说明前把 boot.hint 消费为 OK，只弹一次。
  if [ -f "${PKG_BUILD}/src/service.py" ]; then
    python3 ${PKG_DIR}/scripts/patch-r195-release-hint.py "${PKG_BUILD}/src/service.py" || \
      echo "[R195][WARN] release-hint patch failed" >&2
  fi

  # [R217] 关机/重启时 service.py 未在 Kodi 5 秒内退出：移除 loop 停止后的
  # dbussy 原生 watch/timeout 解绑（真机阻塞到被 kill），并收紧模块线程 join 上限。
  if [ -d "${PKG_BUILD}/src" ]; then
    python3 ${PKG_DIR}/scripts/patch-r217-shutdown.py "${PKG_BUILD}/src" || \
      echo "[R217][WARN] shutdown patch failed" >&2
  fi

  # [R228] 首次向导结束时 lang_new 为空仍执行 InstallAddon()，Kodi 报
  # "invalid number of parameters (should be: 1, is 0)"；仅在选择新语言时调用。
  if [ -f "${PKG_BUILD}/src/resources/lib/oeWindows.py" ]; then
    python3 ${PKG_DIR}/scripts/patch-r228-wizard-installaddon.py \
      "${PKG_BUILD}/src/resources/lib/oeWindows.py" || \
      echo "[R228][WARN] wizard InstallAddon patch failed" >&2
  fi
}

if [ "${DISPLAYSERVER}" = "x11" ]; then
  PKG_DEPENDS_TARGET="${PKG_DEPENDS_TARGET} setxkbmap"
else
  PKG_DEPENDS_TARGET="${PKG_DEPENDS_TARGET} bkeymaps"
fi

post_makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/coreelec
    cp ${PKG_DIR}/scripts/* ${INSTALL}/usr/lib/coreelec

  ADDON_INSTALL_DIR=${INSTALL}/usr/share/kodi/addons/service.coreelec.settings

  # [R34][关于界面品牌图] 官方 Makefile 用 textures/$(DISTRONAME)/*.png 生成两处
  #   resources/skins/<skin>/media/logo.png；本机 DISTRONAME=DuneHD 是软链到 CoreELEC，
  #   所以设置窗口（含「关于」页）左下角一直显示 CoreELEC 红圈 logo。
  #   按上游原有 logo.png 机制（皮肤 XML <texture>logo.png</texture>），在 make install
  #   之后用自研 Dune HD 品牌 logo 幂等覆盖，不动上游源码、不影响其余 40 个 texture。
  if [ -f "${PKG_DIR}/assets/dunehd-logo.png" ]; then
    for _skin_media in \
      ${ADDON_INSTALL_DIR}/resources/skins/Default/media \
      ${ADDON_INSTALL_DIR}/resources/skins/skin.estuary/media; do
      if [ -d "${_skin_media}" ]; then
        cp -f ${PKG_DIR}/assets/dunehd-logo.png ${_skin_media}/logo.png
      fi
    done
  fi

  # [R17] 品牌去 CoreELEC 化：官方插件 about 页 #609/#610 是硬编码的 CoreELEC 介绍与支持链接，
  #   @DISTRONAME@ 占位符只覆盖 #600 等带占位符的条目，覆盖不到这两条。
  #   这里把各语言 strings.po 里这两条的文案改成 DuneHD 蓝光机内容，界面 about 页不再出现 CoreELEC。
  for po in ${ADDON_INSTALL_DIR}/resources/language/*/strings.po; do
    [ -f "${po}" ] || continue
    sed -i \
      -e 's|CoreELEC is created by a global team of Linux and Kodi enthusiasts who contribute time and effort to manage the project, write code, and provide support. We have fun making it. We hope you have fun using it!|DuneHD Pro Vision 4K is a premium 4K Blu-ray player built for cinema-grade playback: Dolby Vision, HDR10+, VS10 processing and lossless audio passthrough, with a native Dune HD experience.|g' \
      -e 's|CoreELEC由一群全球 Linux 和 Kodi 爱好者组成的团队创建，他们贡献时间和精力管理项目、编写代码并提供支持。我们在创造它的过程中乐在其中，也希望您在使用时能享受乐趣！|Dune HD Pro Vision 4K 是面向影院级播放的高端 4K 蓝光机，支持杜比视界、HDR10+、VS10 画质处理与无损音频透传，带来原生 Dune HD 体验。|g' \
      -e 's|https://discourse.coreelec.org|https://www.dune-hd.com|g' \
      -e 's|https://coreelec.org|https://www.dune-hd.com|g' \
      -e 's|https://wiki.coreelec.org|https://www.dune-hd.com|g' \
      -e 's|https://github.com/CoreELEC|https://www.dune-hd.com|g' \
      -e 's|discourse.coreelec.org|www.dune-hd.com|g' \
      -e 's|coreelec.org|www.dune-hd.com|g' \
      -e 's|CoreELEC Team|Dune HD Team|g' \
      -e 's|CoreELEC开发|DuneHD开发|g' \
      -e 's|CoreELEC 团队|Dune HD 团队|g' \
      -e 's|您的CoreELEC安装|您的DuneHD安装|g' \
      -e 's|> CoreELEC >|> DuneHD >|g' \
      -e 's|CoreELEC调试信息|DuneHD调试信息|g' \
      -e 's|］|]|g' \
      -e 's|paste.www.dune-hd.com|paste.coreelec.org|g' \
      -e 's|paste.www.dune-hd.org|paste.coreelec.org|g' \
      "${po}"
  done

  # addon.xml 提供者标识去掉 CoreELEC（插件详情页可见）
  sed -i 's|provider-name="CoreELEC"|provider-name="DuneHD"|g' \
    ${ADDON_INSTALL_DIR}/addon.xml

  # [R43] 插件信息页「更改日志」空白修复：上游 settings 插件无 <changelog>，
  #   Kodi 详情页点开更改日志是一大片空白。注入中英双语 changelog，
  #   Kodi 按 lang 属性随系统语言自动切换（脚本内含幂等判断）。
  python3 ${PKG_DIR}/scripts/inject-changelog.py \
    ${ADDON_INSTALL_DIR}/addon.xml

  ${TOOLCHAIN}/bin/python -Wi -t -B ${TOOLCHAIN}/lib/${PKG_PYTHON_VERSION}/compileall.py ${ADDON_INSTALL_DIR}/resources/lib/ -f
  rm -rf $(find ${ADDON_INSTALL_DIR}/resources/lib/ -name "*.py")

  ${TOOLCHAIN}/bin/python -Wi -t -B ${TOOLCHAIN}/lib/${PKG_PYTHON_VERSION}/compileall.py ${ADDON_INSTALL_DIR}/oe.py -f
  rm -rf ${ADDON_INSTALL_DIR}/oe.py
}

post_install() {
  enable_service backup-restore.service
  enable_service factory-reset.service
}
