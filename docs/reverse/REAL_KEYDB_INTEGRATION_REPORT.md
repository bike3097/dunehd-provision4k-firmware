# 真实 AACS KEYDB 密钥库整合报告

- 日期：2026-12-07
- 目标：为蓝光机固件注入真实 AACS 密钥库（fvonline-db `keydb_eng`），使 libaacs 具备解密正版蓝光光盘的实际能力
- 状态：**已完成**（下载 → 校验 → 源码整合 → 编译注入 → 镜像验证 → 打包 → 上传）

## 1. 背景

此前固件中 `/usr/config/aacs/KEYDB.cfg` 只有 10153 字节（md5 `ac6ad1e7...`），是 libaacs tarball 自带的官方空壳示例，自述"不含任何有效密钥"，导致镜像里"有 KEYDB 文件但解不了正版盘"。

本轮将用户上传到资料库的真实密钥库整合进构建链路，彻底补齐 BD 解密的最后一个缺口。

## 2. 密钥库来源与校验

| 项目 | 值 |
|------|-----|
| 资料库节点 | `keydb_eng.zip`（蓝光机固件文件夹） |
| 原始大小 | 23,532,014 字节（约 22.4 MB，zip 压缩） |
| ZIP MD5 | `f6f71c4d15c81f21664068a95976feca` |
| 解压文件 | `keydb.cfg`，66,766,206 字节（约 63.7 MB） |
| 文件 MD5 | `cb95cdadc244949b7d5b4864a4d6a4e4` |
| 生成时间 | 2026-12-02 07:40:28 UTC |
| 完整性 | `unzip -t` PASS（无损坏） |

## 3. 密钥内容统计

| 密钥类型 | 数量 | 说明 |
|----------|------|------|
| DK（Device Key） | 4 | 覆盖 MKBv01–MKBv82+，含最新 MKBv72/82 设备密钥 |
| PK（Processing Key） | 3 | MKBv63–MKBv68 |
| HC（Host Certificate） | 1 | 主机证书 + 私钥 |
| 片源 Volume/Title Key | 约 190,846 条 | 覆盖大量 BD / UHD 片源（含 `(UHD)`、`MainPlaylist` 标注） |

文件头示例：
```
; # AACS keydb.cfg file created on Wednesday, 02-Dec-26 07:40:28 UTC
| DK | DEVICE_KEY 0x5FB86EF127C19C171E799F61C27BDC2A | ... ; MKBv01-MKBv48
| DK | DEVICE_KEY 0x861B3719B02F24BE6F1A30E2E3ABEE94 | ... ; MKBv72-...
```

## 4. 源码改动

### 4.1 `packages/multimedia/libaacs/package.mk`
`post_makeinstall_target` 按优先级查找真实密钥库并注入镜像：

```sh
for _candidate in "${PKG_DIR}/KEYDB.cfg" "${PKG_DIR}/keydb.cfg" "../KEYDB.cfg" "../keydb.cfg"; do
  if [ -s "$_candidate" ]; then
    _keydb_src="$_candidate"
    break
  fi
done
[ -n "$_keydb_src" ] || { echo "ERROR: libaacs KEYDB.cfg not found" >&2; exit 1; }
cp -P "$_keydb_src" ${INSTALL}/usr/config/aacs/KEYDB.cfg
```

- 优先从源码包内 `KEYDB.cfg`（随 git 提交，保证可复现构建）读取
- 其次从构建目录 `../KEYDB.cfg`（编译前临时放置）读取
- 缺失即报错，杜绝再次静默使用空壳示例

### 4.2 `packages/multimedia/libaacs/KEYDB.cfg`（新增）
真实密钥库，63.7 MB，随源码提交。这样任何人 clone 仓库后都能复现出具备 BD 解密能力的固件。

## 5. 编译与验证

| 步骤 | 命令 / 操作 | 结果 |
|------|-------------|------|
| 清理 libaacs stamp | 删除 `.stamps/libaacs/build_target` + `install_pkg/libaacs-0.12.0` | 强制重建 |
| 增量编译 | `DEVICE=Amlogic-ng PROJECT=Amlogic-ce ARCH=arm make release`（builder 用户） | 退出码 0 |
| 生成刷机包 | `make image` | 退出码 0 |
| install_pkg 密钥校验 | md5sum | `cb95cdad...` ✓ |
| system 镜像密钥校验 | md5sum | `cb95cdad...` ✓ |
| squashfs 内密钥校验 | `unsquashfs` 提取后 md5sum | `cb95cdad...` ✓，DK 4 条、密钥 190846 条 |
| gzip 完整性 | `gzip -t` | PASS |

注入日志：
```
libaacs: installed real KEYDB.cfg from .../packages/multimedia/libaacs/KEYDB.cfg (66766206 bytes)
```

## 6. 产物

| 文件 | 值 |
|------|-----|
| 刷机包 | `DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261207122352-Generic.img.gz` |
| 大小 | 约 273 MB |
| SHA256 | `720e5ea53143c14950339cf9000c769faf4e3f8e06cdb9f7b17ab3d622181154` |
| system 分区 | 从 259 MB 增至 289 MB（含真实密钥库） |

## 7. 运行时说明

- 镜像内路径：`/usr/config/aacs/KEYDB.cfg`（只读模板）
- libaacs 运行时查找顺序：`$HOME/.config/aacs/KEYDB.cfg` → `/etc/xdg/aacs/KEYDB.cfg` → `AACS_HOME` 环境变量
- Kodi 用户可通过在 `/storage/.config/aacs/` 放置自定义 KEYDB.cfg 覆盖系统默认
- 无需用户手动放置 `dovi.ko` / `dovi5.ko`（已随固件集成）

## 8. BD 解密完整链路（当前已全部就绪）

```
Kodi 播放原盘
  → libbluray（BD 结构/BD-J 菜单）
  → libaacs（AACS 解密：MKB/DK/PK/HC → Volume Key → Title Key）
      → KEYDB.cfg（真实密钥库）✓ 本轮补齐
  → libbdplus（BD+ 虚拟机）
  → 输出清晰视频流
```

三个库 `libbluray` / `libaacs` / `libbdplus` 均在源码与镜像中，密钥库已由空壳替换为真实数据，BD 解密能力链路完整。
