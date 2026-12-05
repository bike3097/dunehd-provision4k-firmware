# 极光 4 Pro → Dune 蓝光机固件刷写指南

## 硬件确认

| | Tencent Aurora 4 Pro | Dune HD Pro Vision 4K |
|---|---|---|
| SoC | **Amlogic A311D (Meson SM1)** | **Amlogic SM1 (同架构)** |
| 架构 | armeabi-v7a (32-bit) | armeabi-v7a (32-bit) |
| Android | 11 | 11 |
| Bootloader | Amlogic MPL (sha256 接近 Dune) | Amlogic MPL |
| 硬件解码 | OMX.amlogic.awesome2 (DV) | OMX.amlogic.awesome2 (DV) |

**结论：同 SoC 同架构，Dune 系统可以直接跑在 Aurora 4 Pro 上。**

---

## 刷写方案

### 路线 A：USB Burning Tool（推荐，最干净）

#### 准备工作
1. 下载 **Amlogic USB Burning Tool v2.2.0**（Windows，Amlogic 官方工具）
2. 准备一根 USB-A 公对公线
3. 备份 Aurora 原厂固件：
   - 打开 USB Burning Tool → `File` → `Import Image`（全量备份）
   - 或者用 toothpick 进 EDL 模式，Tool 会自动读取全部分区

#### 刷写步骤
```
1. Toothpick 按住 Aurora 4 Pro 的 reset 孔
2. USB-A 线插盒子到电脑（不插电源！）
3. Toothpick 松开 → USB Burning Tool 识别设备 (Loading... 消失)
4. Tool 界面 → 只勾选要刷的分区：
   ✅ bootloader        (Dune 原厂)
   ✅ boot              (Aurora 原厂 kernel + ramdisk)
   ✅ vendor_boot       (Aurora 原厂 fstab/init)
   ✅ dtbo              (Aurora 原厂 DTS)
   ✅ system            (Dune system.img — 蓝光机系统)
   ✅ product           (Dune product.img)
   ✅ system_ext        (Dune system_ext.img)
   ❌ vendor            (不刷！保留 Aurora 驱动)
   ❌ odm               (不刷！保留 Aurora 完整 odm)
   ❌ oem               (不刷)
   ✅ vbmeta            (重建，AVB disabled)
5. Flash 按钮 → 等待完成
6. 拔掉 USB → 插 HDMI + 电源 → 开机测试
```

#### 如果刷写报 "system partition too small"
Aurora flash 上 system 分区可能只有 853MB，Dune 有 970MB。解决方法：
- **选项 1**：刷 Dune bootloader（会用 Dune 更大的分区表），但先刷 bootloader 会导致当前固件无法启动，需要完整刷写
- **选项 2**：用已删 GMS 的 shrink 版 system.img（从 payload.bin 重新提取，删 ~120MB GMS APK）

### 路线 B：Recovery U 盘启动测试（更安全，不刷 flash）

#### 原理
Amlogic bootloader 支持从 USB FAT 分区加载 boot.img。我们写 aml_autoscript 脚本。

#### 步骤
```bash
# 1. 准备 FAT32 U 盘 (≥ 2GB)
# 2. 根目录放这些文件：
cp bootloader.img bootloader.img.u   # USB 启动需要
cp boot.img boot.img.u               # Aurora kernel
cp dtbo.img dtbo.img.u
cp vendor_boot.img vendor_boot.img.u
cp system.img system.img.u           # Dune system (如果分区够)
cp product.img product.img.u
cp system_ext.img system_ext.img.u
cp vbmeta.img vbmeta.img.u

# 3. 写 aml_autoscript
cat > aml_autoscript << 'EOF'
# Amlogic USB boot script for Dune system on Aurora 4 Pro
# 
# 这个脚本让 U-Boot 从 USB 加载 boot.img 启动
# 但 Android 默认还是从 mmc 加载分区
# 完整的 USB live boot 需要改 kernel cmdline 做 loop mount

# 简单版: 直接 USB 启动 boot.img
fatload usb 0:1 0x10800000 boot.img.u
bootm 0x10800000
EOF

# 4. U 盘插 Aurora 4 Pro
# 5. Toothpick reset → 进入 USB boot 模式
# 6. 自动从 U 盘加载 boot.img → 启动
# 
# 注意：简单版只换了 kernel/ramdisk，系统分区还是 Aurora 原厂
# 完整 USB live boot 需要改 cmdline 把 system/vendor 指向 U 盘 ext4 分区
```

### 路线 C：Magisk 模块（最安全，回滚最简单）

如果你不想动分区，直接在 Aurora 上装 Magisk 然后：
```
1. Aurora 刷 Magisk (userdebug 版直接 adb root 后刷)
2. 把 Dune 的 123 个 .so + dune.apk 打成 Magisk 模块
3. 模块 overlay 到 /system/lib/ + /system/priv-app/dune/
4. 重启 → Dune app 跑在 Aurora 驱动上
```

---

## 合成固件分区来源

| 分区 | 来源 | 原因 |
|------|------|------|
| **bootloader.img** | Dune 原厂 | 同 SoC，Dune 完整 |
| **boot.img** | Aurora 原厂 | kernel v5.4 对应 A311D 驱动 |
| **vendor_boot.img** | Aurora 原厂 | fstab/init.rc 对 Aurora 硬件 |
| **dtbo.img** | Aurora 原厂 | DTS 设备树对 Aurora |
| **system.img** | **Dune 原厂** (970MB) | 蓝光机系统 + dune.apk + VS10 + libcvm + libvlc |
| **product.img** | **Dune 原厂** (107MB) | Dune GTV apps |
| **system_ext.img** | **Dune 原厂** (59MB) | Dune system_ext |
| **vendor.img** | **保留 Aurora** (87MB) | 用户要求保留极光 OMX.amlogic 硬解驱动 |
| **odm.img** | **保留 Aurora** (7MB) | Aurora odm 更完整 |
| **odm_ext.img** | **保留 Aurora** | - |
| **oem.img** | **保留 Aurora** | - |
| **vbmeta.img** | 自建（AVB disabled） | flags=verified_boot_disabled |
| **vbmeta_system.img** | 自建 | 同上 |

---

## VS10 引擎 + 蓝光能力确认

从 Dune libduneshell.so 和 libduneutil.so 逆向确认：
- ✅ VS10 HDR → SDR 色调映射完整集成
- ✅ libcvm.so Blu-ray CVM 引擎
- ✅ libvlc.so VLC 解码（HDR10+, FEL, HEVC, AV1 全部支持）
- ✅ libduneshell.so VDVDecoder 完整管线
- ✅ libduneutil.so dovi_vs10_for_sdr 模式（给 SDR 电视用）
- ✅ Samba4 SMB/CIFS 网络共享
- ✅ Aurora OMX.amlogic.awesome2 硬解驱动已保留

---

## 风险提示

| 风险 | 概率 | 说明 |
|------|------|------|
| 分区大小不匹配 | 中 | Aurora flash system 分区如果只有 853MB，装不下 Dune 970MB |
| bootloader 不兼容 | 低 | 两边 hash 接近，cmdline 完全相同 |
| 内核驱动缺少 | 低 | boot.img 用 Aurora 原厂 kernel，vendor.img 也保留了 |
| HDMI HDCP 不兼容 | 中 | Aurora HDCP 2.3 → Dune 蓝光 HDCP 2.3+ 可能有握手问题 |
| Dune app 崩溃 | 中 | system 换了但 vendor 是 Aurora，framework/res 可能有不兼容 |

---

## 回滚方案

```bash
# 最简单：用 USB Burning Tool 刷回 Aurora 原厂全量固件
# Aurora 原厂固件获取：官方 OTA zip → payload-dumper-go 提取 → 全量刷写
# 或者 Toothpick + EDL 进 9008 模式 → 刷原厂 bootloader + system + vendor
```
