# ============================================================
# Aurora Firmware — 顶层 Makefile
# ============================================================

TOP := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))

export TOP KERNEL := $(TOP)/kernel/linux
export MEDIA      := $(TOP)/kernel/media_modules-aml
export OUT        := $(TOP)/out

CROSS ?= aarch64-linux-gnu-
export CROSS COMPILE := $(CROSS)
export ARCH := arm64

.PHONY: all kernel modules dtb dtimg bootimg media rootfs clean toolchain

help:
	@echo "Aurora Firmware — 自研构建"
	@echo ""
	@echo "  make kernel    — 编译内核 Image + dtbs + modules"
	@echo "  make modules   — 收集所有 .ko 到 out/modules/"
	@echo "  make dtb       — 独立 DTS 验证 (compile_dtb.sh)"
	@echo "  make media     — 编译 media_modules-aml"
	@echo "  make rootfs    — 构建 initramfs rootfs.cpio.gz"
	@echo "  make dtimg     — 打包 dt.img"
	@echo "  make bootimg   — 打包 boot.img"
	@echo "  make all       — 以上全部"
	@echo "  make clean     — 清理 out/"
	@echo "  make toolchain — 安装交叉工具链"

all: kernel modules dtb rootfs

kernel:
	@bash $(TOP)/build.sh kernel

modules:
	@bash $(TOP)/build.sh modules

dtb:
	@bash $(TOP)/build.sh dtb

media:
	@bash $(TOP)/build.sh media

rootfs:
	@bash $(TOP)/build.sh rootfs

dtimg:
	@bash $(TOP)/build.sh dtimg

bootimg:
	@bash $(TOP)/build.sh bootimg

toolchain:
	@bash $(TOP)/scripts/toolchain.sh

clean:
	rm -rf $(OUT)
	@echo "✅ out/ 已清理"
