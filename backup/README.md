# Dune HD Pro Vision 4K 固件资源备份

> 官方最新稳定版固件的解包资源备份，供本项目（腾讯极光4 Pro / S905X4-J / ohm 平台）蓝光播放器移植参考。
> 备份时间：2026-12-05

## 一、固件来源

| 项目 | 值 |
|------|-----|
| 机型 | Dune HD Pro Vision 4K（型号代码 **tv184a**） |
| 平台 | Amlogic **S905X4-J** / Meson SC2 / **ohm**（与本项目目标硬件同平台） |
| 版本 | **`260724_0207_r24`（the latest stable version，2026-07-24）** |
| 官网 | https://dune-hd.com/firmware/provision4k |
| 下载源 | `http://files8.dune-hd.com/firmware/tv184a/dune_firmware_tv184a_260724_0207_r24.dff` |
| 原始文件 | `dune_firmware/dune_firmware_tv184a_260724_0207_r24.dff`（582 MiB） |
| 原始文件 MD5 | `3ae58621032147457ed9cd9c1f256d20` |
| 系统指纹 | `Amlogic/ohm/ohm:11/RD2A.211001.002/R3.20260724:userdebug/test-keys` |

## 二、dovi.ko 提取结果（核心目标）

从 `odm.img` 的 `/lib/modules/dovi.ko` 提取，配套固件从 `odm_ext.img` 的 `/firmware/dovi_fw.bin` 提取。

| 文件 | 路径 | 大小 | MD5 |
|------|------|------|-----|
| **dovi.ko** | `extracted/dovi/dovi.ko` | 1.6 MB | `3b323ffc39a95a88a5eff262007e62a6` |
| dovi_fw.bin | `extracted/dovi/dovi_fw.bin` | 226 KB | `51403b38f37f8db9649f44dbb5da81d2` |

`dovi.ko` 验证信息：
- ELF 64-bit LSB relocatable, **ARM aarch64**, not stripped
- `description=Amlogic Dolby Vision Driver`
- `vermagic=5.4.61-android11-2-01729-g196c0250be55 SMP preempt mod_unload modversions aarch64`
- 内核版本 **5.4.x**，与 CoreELEC-NE（Kernel 5.4）方案匹配，可复用

> 注：项目文档 `FIRMWARE_COMPARISON.md` 中记录了 dovi.ko 提取需求，但当时标注"还没搜、boot 加密"。本次通过 payload 解包 + 分区挂载，已在 `odm.img` 中成功定位并提取。

## 三、解包方法（可复现）

```bash
# 1. .dff 是自定义封装：前 4096 字节为头，偏移 4096 起为标准 OTA ZIP
dd if=<固件>.dff of=unpacked/dune_ota.zip bs=4096 skip=1

# 2. 解压 OTA ZIP 得到 payload.bin
unzip -o unpacked/dune_ota.zip -d unpacked/

# 3. 用 payload_dumper 解包各分区镜像
payload_dumper unpacked/payload.bin --out partitions

# 4. 挂载 ext 分区提取资源
mount -o loop,ro partitions/odm.img /tmp/mnt
cp /tmp/mnt/lib/modules/dovi.ko extracted/dovi/
umount /tmp/mnt
```

## 四、目录结构

```
backup/
├── README.md                         本说明
├── dune_firmware/                    原始固件与解包产物
│   ├── dune_firmware_tv184a_260724_0207_r24.dff   原始 .dff 固件
│   ├── unpacked/                     .dff 内的 OTA ZIP 解包内容
│   │   ├── dune_ota.zip              从 .dff 偏移 4096 截取的 OTA 包
│   │   ├── payload.bin               OTA payload (610 MB)
│   │   ├── payload_properties.txt
│   │   ├── care_map.pb
│   │   └── META-INF/                 metadata / otacert
│   └── partitions/                   13 个分区镜像（boot/vendor/system/odm 等）
├── extracted/                        提取的分类资源
│   ├── dovi/                         ★ Dolby Vision 核心包
│   │   ├── dovi.ko                   DV FEL 驱动（来自 odm.img）
│   │   └── dovi_fw.bin               DV 固件（来自 odm_ext.img）
│   ├── vendor_modules/               73 个 vendor 内核模块（按用途分类）
│   │   ├── wifi/     (25)            RTL/BCM/MTK WiFi 全家桶 + dhdpci.ko
│   │   ├── bt/       (5)             蓝牙驱动
│   │   ├── video_decode/ (33)        amvdec_* 硬解 + 编码 + 解码公共
│   │   ├── gpu_display/  (2)         mali.ko / vpu.ko
│   │   ├── other/    (6)             aml_chcon / firmware / encoder 等
│   │   └── modules.*                 modules.alias / modules.dep / modules.symbols
│   ├── vendor_firmware/              vendor firmware (86 个 WiFi/BT 固件)
│   ├── odm_ext_firmware/             odm_ext firmware（含 dovi_fw.bin 副本）
│   ├── bluray/                       蓝光组件（11 MB，73 文件）
│   │   ├── vbdj/lib/                 BD-Java 引擎：bluco.jar + JRE + 字体
│   │   ├── config/                   bd.cfg / egl.cfg / flash_config.cfg
│   │   ├── phplib/                   Dune 插件 PHP 框架
│   │   └── translations/             多语言（含简体中文）
│   ├── dune_apps/                    Dune 系统应用
│   │   ├── dune.apk                  Dune HD Player
│   │   └── DuneHDSystemUI.apk        Dune OS SystemUI
│   ├── dune_os/                      Dune OS 配置与服务环境
│   └── dolby_config/                 各分区 build.prop + Dolby 配置
├── tencent_firmware/                 腾讯极光4 Pro 原厂 OTA（20210714）
│   ├── 202107141618488034_update.zip  原厂 OTA (495 MB)
│   ├── unpacked/                     payload.bin + 属性文件
│   ├── partitions/                   14 个分区镜像（含 dt.img / dtbo.img）
│   └── dts/                          ★ dt.img 反编译产物（DTS 对照依据）
│       ├── aurora4pro_original.dtb   从 dt.img 提取的原始 DTB (69669 字节)
│       ├── aurora4pro_original.dts   反编译 DTS (3920 行, amlogic-dt-id=sc2_s905x4_ah212)
│       └── sc2_s905x4_tencent_aurora4pro.fixed.dtb  修复后编译验证 DTB (72447 字节)
```

## 五、与项目文档的对应关系

资源对应 `BLURAY_COREELEC_DEV.md` §2.3「移植清单（从 Dune 拿）」：

| 移植项 | 状态 | 位置 |
|--------|------|------|
| dovi.ko | ✅ 已提取 | `extracted/dovi/dovi.ko` |
| Dune HD Player | ✅ 已提取 | `extracted/dune_apps/dune.apk` |
| BD-Java（蓝光菜单） | ✅ 已提取 | `extracted/bluray/vbdj/lib/bluco.jar` |
| Dune libbluray / 插件 | ✅ 已提取 | `extracted/bluray/` |
| Dolby MS12 配置 | ⚠️ 原分区仅 1 字节占位文件 | `odm.img:/etc/ms12/libdolbyms12.so` |
| amvdec_* 硬解 / mali / vpu / dhdpci | ✅ 已提取 | `extracted/vendor_modules/` |

## 六、说明

- 本项目 `.gitignore` 已忽略 `*.img / *.bin / *.ko / *.dff / *.zip`，上述二进制资源不会入库，仅作本地参考备份。
- 所有 proprietary 二进制仅供固件移植研究，版权归原厂所有。
