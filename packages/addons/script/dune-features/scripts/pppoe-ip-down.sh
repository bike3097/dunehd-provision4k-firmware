#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# [R78] pppd ip-down-script 包装：恢复拨号前 DNS。
exec sh /usr/lib/coreelec/pppoe-ctl.sh --ip-down "$@"
