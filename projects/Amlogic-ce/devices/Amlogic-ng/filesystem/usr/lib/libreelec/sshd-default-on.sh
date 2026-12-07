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
# 如需临时关闭 SSH：创建 /storage/.cache/services/sshd.disable 后重启即可。

CONF="/storage/.cache/services/sshd.conf"
DISABLE="/storage/.cache/services/sshd.disable"

mkdir -p /storage/.cache/services 2>/dev/null

# 用户显式禁用开关优先
if [ -e "$DISABLE" ]; then
  rm -f "$CONF"
  exit 0
fi

# 已存在则完全保留用户自定义内容，不覆盖
if [ -f "$CONF" ]; then
  exit 0
fi

# 与 CoreELEC 设置界面「开启 SSH」写入的格式一致；空 SSH_ARGS 表示使用默认 sshd_config（22 端口）
printf '%s\n' 'SSH_ARGS=' > "$CONF"
chmod 644 "$CONF"

exit 0
