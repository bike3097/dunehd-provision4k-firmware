# SPDX-License-Identifier: GPL-2.0-or-later
# [R32] DuneHD 增强功能控制入口（精简 script addon）
# ---------------------------------------------------------------------------
# 背景（为什么要新建这个 addon）：
#   R17 移除了自研 script.dune-settings（自带 6x2 图标主界面 + 自研窗口，
#   与"不替代官方 UI"原则冲突）；R18 把功能脚本改为系统级工具装到
#   /usr/lib/coreelec/，但没有 GUI 入口。R31 错误地把功能状态贴到皮肤
#   DialogPlayerProcessInfo.xml 当"只读标签"，既点不动又误导（VXP 名义）。
#   R32 纠正：本 addon 只做"菜单入口"——安装到 Kodi 官方 addons 目录，
#   出现在「插件/程序」菜单，用 Kodi 原生 Dialog().select() 呈现分类，
#   调用 /usr/lib/coreelec/ 下脚本。不自研窗口、不改官方皮肤、不替代官方 UI。
# ---------------------------------------------------------------------------
# 能力（诚实降级，对齐 REVERSE_4PRO_FEATURE_ADJUDICATION.md）：
#   - 视频 → 画质档位（原 VXP，改名 Picture Preset，标注软件近似非原厂 VXP）
#   - 视频 → AI PQ 档位（软件近似，4Pro 内核 AI-PQ 节点存在才写）
#   - 视频 → 画质/AIPQ 节点探测
#   - 系统 → 设备指纹 / 设备绑定状态 / 注册
#   - 高级 → 硬件探测（原 ESS/FIP，改名 USB VFD 探测）
# 中英双语：resources/language/resource.language.{en_gb,zh_cn}。
# 打包范式同 skin-deps：makeinstall_target 直接装 /usr/share/kodi/addons/。

PKG_NAME="dune-control"
PKG_VERSION="1.0.17"
PKG_ARCH="any"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://github.com/CoreELEC/CoreELEC"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain kodi"
PKG_SECTION="script"
PKG_SHORTDESC="DuneHD Enhancements control menu (native Kodi dialogs)"
PKG_LONGDESC="Lightweight Kodi script addon exposing DuneHD enhancement features (picture preset, AI PQ, device fingerprint/guard, USB VFD detection) via native dialogs, calling system scripts. Honest capability labels: no Realtek VXP/ESS hardware on Amlogic 4Pro."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  local DEST="${INSTALL}/usr/share/kodi/addons/script.dune-control"
  mkdir -p "${DEST}"
  cp -a "${PKG_DIR}/addon.xml" "${PKG_DIR}/default.py" "${PKG_DIR}/service.py" \
        "${PKG_DIR}/dune_menu_log.py" "${PKG_DIR}/settings_backup.py" \
        "${PKG_DIR}/live_assistant.py" "${PKG_DIR}/emby_rules.py" \
        "${PKG_DIR}/emby_writeback.py" "${PKG_DIR}/player_memory.py" \
        "${PKG_DIR}/state_store.py" \
        "${PKG_DIR}/ops_tools.py" \
        "${PKG_DIR}/resources" "${DEST}/"
  find "${DEST}" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true

  # [R206] Kodi 启动前应用 pending 恢复包：防止运行期恢复的 guisettings/皮肤设置被
  # Kodi 退出写回覆盖；无 pending 时 ConditionPathExists 直接跳过，不影响 Kodi 启动。
  mkdir -p "${INSTALL}/usr/lib/systemd/system"
  cp "${PKG_DIR}/system.d/dune-settings-restore.service" \
     "${PKG_DIR}/system.d/dune-skin-reset.service" \
     "${PKG_DIR}/system.d/dune-emby-writeback.service" \
     "${PKG_DIR}/system.d/dune-emby-writeback.timer" \
     "${INSTALL}/usr/lib/systemd/system/"
}

post_install() {
  enable_service dune-settings-restore.service
  # [R208] 皮肤设置重置待生效服务（仅在 pending 标记存在时运行）
  enable_service dune-skin-reset.service
  # [R207] Emby 回写定时器（2 分钟间隔，开机 90s 后首跑；无 session 自动跳过）
  enable_service dune-emby-writeback.timer
}
