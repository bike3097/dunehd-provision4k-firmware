# extra/ 驱动白名单（腾讯极光4 Pro 蓝光机）

> 精简基准：腾讯原厂 `vendor/modules.load` 实际加载清单 + Dune HD 固件功能集对照。
> 原则：**只保留 A4111 硬件 + 蓝光播放必需驱动**，其余移入 `_removed/`（可回退）。

## 一、保留驱动（40 个 .ko，部署时安装到 `/storage/.config/extra/`）

| 分类 | 驱动 | 数量 | 用途 |
|------|------|------|------|
| **Dolby Vision** | `dovi.ko` + `dovi_fw.bin` | 1 | DV FEL 双层（原厂 odm.img，vermagic 5.4.61） |
| **WiFi** | `dhdpci.ko` | 1 | BCM43752 PCIe WiFi（PCI ID 14e4） |
| **视频解码** | `amvdec_*`（av1/h264/h265/vp9/mpeg/mjpeg/avs/vc1…）、`*_v4l`、`decoder_common`、`amlogic_fbc_lib`、`hdr10_tmo_alg`、`media_clock`、`media_sync`、`video_framerate_adapter`、`amvdec_ports` | 32 | AV 硬解码核心（蓝光原盘/4K@60） |
| **GPU/显示** | `mali.ko`、`vpu.ko` | 2 | Mali-G31 GPU + VPU 显示引擎 |
| **系统** | `aml_aucpu.ko`、`aml_chcon.ko`、`firmware.ko`、`stream_input.ko` | 4 | 音频 CPU / Selinux / 固件加载 / 解码输入 |

> 注：CoreELEC 21.3 解码主体是**内核内置**（`CONFIG_AMLOGIC_MEDIA_*`），这里的 `amvdec_*.ko` 作为兼容备份保留，是否实际 insmod 由 autostart.sh 决定；`autostart.sh` 仅强制加载 `dovi`、`dhdpci`、`aml_chcon`、`firmware`。

## 二、已移除驱动（移入 `_removed/`，可回退）

| 驱动 | 移除理由 | 依据 |
|------|----------|------|
| `8822cs.ko` | Dune RTL8822CS **SDIO** WiFi；4Pro 是 BCM43752 **PCIe**，物理接口不匹配，加载无效 | `FIRMWARE_COMPARISON.md` §2.3、原厂 modules.alias |
| `amvenc_multi.ko` | 视频编码，蓝光播放器不编码 | `FUNCTION_COMPARISON.md` §2.1、`BLURAY_COREELEC_DEV.md` §6.1 |
| `jpegenc.ko` | JPEG 编码，播放器不需要 | 同上 |
| `encoder.ko` | 编码通用，播放器不需要 | 同上 |

**回退**：如需恢复，将 `_removed/*.ko` 移回上级目录即可（部署脚本会自动安装）。

## 三、白名单校验（可选，构建/CI 用）

```sh
# 校验 extra/ 不含被禁驱动
for m in 8822cs amvenc_multi jpegenc encoder amvenc; do
  [ -f "extra/$m.ko" ] && { echo "ERROR: $m.ko 不应在白名单目录"; exit 1; }
done
echo "extra/ 白名单校验通过"
```

## 四、与内核精简的关系

- 内核 config 层：`build-custom/slim/amlogic-ne-slim.sh` 关闭编码相关 config（如需，追加 `off CONFIG_AMLOGIC_VENC*`）。
- 部署层：本目录白名单 + `scripts/deploy.sh` 只安装 `extra/*.ko`（`_removed/` 不会被安装）。
- 两层配合，确保"编码/Dune SDIO WiFi"功能从内核到模块都被移除。
