#!/usr/bin/env python3
# [R67] BCM43752 模块硬复位：走内核 aml_wifi 自己导出的 /dev/wifi_power。
#
# 为什么只有这条路能真正复位：
#   aml_wifi 平台驱动（drivers/amlogic/wifi/wifi_dt.c）在 ah212 基树里就绑着
#   wifi.power_on_pin = <&gpio GPIOX_6 ACTIVE_HIGH>，GPIO 56 由它独占。dhd 的
#   BCMDHD_PLATDEV 分支读 adapter->pdev->dev.of_node，PCI 设备没有 DT 子节点时
#   为 NULL，所以 dmesg 里永远是 gpio_wl_reg_on=-1 —— 补 DTB 属性解决不了，
#   硬塞还会和 aml_wifi 抢脚（-EBUSY）。
#   而 aml_wifi 把 "掉电 200ms -> 上电 200ms + 整条 PCIe 总线 rescan" 做成了
#   ioctl：_IO('m', 3) = 0x6d03（WIFI_POWER_UP）。它内部顺序是
#     pci_remove()（含父桥） -> set_wifi_power(0) -> 200ms
#     -> set_wifi_power(1) -> 200ms -> pci_reinit()（bus rescan 最多 20 次）
#   这一段就是软重启缺失的“低电平脉冲 + 链路重训”，且不会碰到 sysfs/DTB。
#
# 退出码：0 成功；2 设备节点不存在（aml_wifi 未启 / 非 PCIe 方案）；3 ioctl 失败或等待时间内未重新枚举。

import errno
import fcntl
import os
import sys
import time

DEV = os.environ.get("WIFI_POWER_DEVICE", "/dev/wifi_power")
CMD_UP = 0x6D03  # _IO('m', 3) WIFI_POWER_UP
CMD_DOWN = 0x6D04  # _IO('m', 4) WIFI_POWER_DOWN
BCM_VID, BCM_DID = "0x14e4", "0x449d"


def find_bcm():
    base = "/sys/bus/pci/devices"
    try:
        names = os.listdir(base)
    except OSError:
        return None
    for n in sorted(names):
        p = os.path.join(base, n)
        try:
            # sysfs 属性内容是纯 ASCII（十六进制 id），显式声明避免设备上
            # LANG 为空时默认编码退化成 ASCII 之外的意外，也让 pylint 静态可查。
            with open(os.path.join(p, "vendor"), encoding="ascii", errors="replace") as f:
                v = f.read().strip()
            with open(os.path.join(p, "device"), encoding="ascii", errors="replace") as f:
                d = f.read().strip()
        except OSError:
            continue
        if v == BCM_VID and d == BCM_DID:
            return n
    return None


def do_ioctl(cmd, label):
    try:
        fd = os.open(DEV, os.O_RDWR)
    except OSError as e:
        if e.errno == errno.ENOENT:
            print("ERROR: %s not present (aml_wifi not enabled?)" % DEV)
            return 2
        print("ERROR: open %s: %s" % (DEV, e.strerror))
        return 3
    try:
        fcntl.ioctl(fd, cmd, 0)
    except OSError as e:
        print("ERROR: ioctl %s (0x%04x) on %s: %s" % (label, cmd, DEV, e.strerror))
        return 3
    finally:
        os.close(fd)
    print("OK: ioctl %s (0x%04x) issued" % (label, cmd))
    return 0


def main():
    args = sys.argv[1:]
    if args and args[0] in ("-h", "--help"):
        print(__doc__ or "usage: wifi-power-cycle.py [--up|--down|--check] [--wait N]")
        return 0
    cmd, label = CMD_UP, "WIFI_POWER_UP"
    if "--down" in args:
        cmd, label = CMD_DOWN, "WIFI_POWER_DOWN"

    if "--check" in args:
        bdf = find_bcm()
        print("INFO: %s %s" % (DEV, "present" if os.path.exists(DEV) else "missing"))
        print("INFO: BCM 14e4:449d %s" % (bdf if bdf else "not on bus"))
        return 0 if os.path.exists(DEV) else 2

    wait = 6
    if "--wait" in args:
        i = args.index("--wait")
        if i + 1 < len(args):
            try:
                wait = int(args[i + 1])
            except ValueError:
                pass

    rc = do_ioctl(cmd, label)
    if rc or cmd == CMD_DOWN:
        return rc

    # 等芯片重新出现在总线上（ioctl 内部已 rescan，这里只是复核）
    deadline = time.time() + wait
    while time.time() < deadline:
        bdf = find_bcm()
        if bdf:
            print("OK: BCM 14e4:449d back on bus as %s" % bdf)
            return 0
        time.sleep(0.5)
    print("WARN: BCM 14e4:449d not re-enumerated within %ds" % wait)
    return 3


if __name__ == "__main__":
    sys.exit(main())
