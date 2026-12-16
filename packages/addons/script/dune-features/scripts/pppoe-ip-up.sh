#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# [R78] pppd ip-up-script 包装：应用 PPPoE 下发的 DNS。
exec sh /usr/lib/coreelec/pppoe-ctl.sh --ip-up "$@"
