#!/bin/sh
#
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] 默认开启 SSH。
#
# 原理：openssh 包的 sshd.service 已随镜像 enable（multi-user.target.wants 有链接），
# 但被两个弱触发条件拦截：
#   ConditionKernelCommandLine=|ssh
#   ConditionPathExists=|/storage/.cache/services/sshd.conf
# 两者都不满足时 sshd 不启动 —— 这就是出厂默认连不上 SSH 的原因。
#
# 本脚本在 sshd.service 之前运行，确保官方 SSH 开关文件存在，令
# ConditionPathExists 命中，从而免 cmdline、免人工进设置界面即可开机开 SSH。
# 默认 root 密码（libreelec）与 sshd_config 一律不改。
#
# 与 CoreELEC 设置界面「关闭 SSH」兼容：
#   * 首次开机（无 sshd.conf、无初始化标记）→ 自动创建 sshd.conf 并写标记；
#   * 之后用户在设置里关闭 SSH（CoreELEC 会移除 sshd.conf）→ 检测到标记后不再重建，
#     重启仍保持关闭；重新在设置里打开 SSH 会重新生成 sshd.conf，标记自动保留。
#   * 如需临时强制关闭 SSH：创建 /storage/.cache/services/sshd.disable 后重启；
#     移除该文件后，下次开机会恢复默认开启。
#
# SYSROOT 可覆盖根目录便于离线回归测试（真机为空）。

SYSROOT="${SYSROOT:-}"
ROOT="${SYSROOT%/}"
CONF="${ROOT}/storage/.cache/services/sshd.conf"
DISABLE="${ROOT}/storage/.cache/services/sshd.disable"
SEEN="${ROOT}/storage/.cache/services/sshd.default-created"

mkdir -p "${ROOT}/storage/.cache/services" 2>/dev/null

# 用户显式禁用开关优先；同时清除默认初始化标记，移除 disable 文件后可恢复默认开启
if [ -e "$DISABLE" ]; then
  rm -f "$CONF" "$SEEN"
  exit 0
fi

# 已存在则完全保留用户自定义内容，不覆盖；补写初始化标记，
# 使用户以后在设置界面关闭 SSH（移除 sshd.conf）时不会被脚本重新打开
if [ -f "$CONF" ]; then
  : > "$SEEN" 2>/dev/null
  exit 0
fi

# 初始化标记已存在但 sshd.conf 被移除 → 用户在设置界面关闭了 SSH，尊重其选择
if [ -e "$SEEN" ]; then
  exit 0
fi

# 首次刷机初始化：与 CoreELEC 设置界面「开启 SSH」写入的格式一致；
# 空 SSH_ARGS 表示使用默认 sshd_config（22 端口）
if printf '%s\n' 'SSH_ARGS=' > "$CONF" 2>/dev/null; then
  chmod 644 "$CONF" 2>/dev/null
  : > "$SEEN" 2>/dev/null
fi

exit 0
