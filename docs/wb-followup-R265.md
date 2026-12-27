# R265 / beta110 WB 构建交接

- 固件：`1.0.1R1beta110`（源码已提交，未 WB 构建）
- 分支：`coreelec-21-cpm`
- 变更摘要：修复 beta109 启动约 9s 无限重启/回退安卓；新增 pstore 早抓取；修正 selftest overlay 校验。

## 1. 构建前核对

1. 拉取 `coreelec-21-cpm` 最新提交。
2. 确认 `projects/Amlogic-ce/devices/Amlogic-ng/options` 为 `DUNE_RELEASE_TAG="1.0.1R1beta110"`。
3. 确认存在：
   - `projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml/patches/001-R265-disable-dhd-fw-coredump-bugon.patch`
   - `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta110`
   - `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/boot-trace.sh` 中 `capture_pstore` 与 `pstore-` 逻辑
   - `packages/addons/script/dune-features/scripts/dune-selftest.sh`：`SELFTEST_VER="6.9"`，R261 overlay 检查使用 `modinfo -F version`

## 2. 构建（beta109 基础上增量即可，必须真正重编 ap6xxx-aml）

1. 清理/重建 `ap6xxx-aml` 包，确认补丁被应用（`patch -p1` 在 `bcmdhd.101.10.591.x/Makefile` 中命中 R265 过滤块）。
2. 重新生成镜像 tar 与 Generic.img.gz；不要复用 beta109 的旧 `dhdpci.ko`。
3. 若 WB 平台支持单包构建，优先重建 `ap6xxx-aml` 后打包镜像；否则增量编译 beta110 全量镜像。

## 3. 构建产物必检项

1. 解包 `target/SYSTEM`，取 `/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`：
   - 版本串仍为 `101.10.591.33.20`（`modinfo -F version` 或 `strings`），证明未回退 103 预编译。
   - 必须**不含** `scheduling mem dump`、`Force BUG_ON`、`BUG_ON for pcie link down` 字符串（`DHD_FW_COREDUMP` 已过滤）。
   - 应仍可查到 `DHD` / `dhdpci` 模块版本信息与 `__versions` 段；`module_layout` CRC 应与 beta109 同树内核一致（构建后可用 `readelf -x __versions` 复核）。
2. `/etc/os-release` 与 `/etc/release` 为 `1.0.1R1beta110`；`/usr/lib/coreelec/dune-selftest.sh` 为 `SELFTEST_VER="6.9"`。
3. `/usr/lib/libreelec/boot-trace.sh` 包含 `capture_pstore /sys/fs/pstore` 与 `/var/lib/systemd/pstore` 两行。
4. 校验 `SYSTEM.md5`、`KERNEL.md5` 与 tar 内实际文件一致；记录 tar / img.gz / `dhdpci.ko` / `kodi.bin` / `dtb.img` SHA256。

## 4. 真机验收（升级 beta110）

1. 升级后确认进入 CoreELEC 桌面，无反复硬复位、无首次升级回退安卓；`/flash/boot-trace/boot-N.log` 出现 `MILESTONE M1/M2/M3`。
2. 查看 WiFi：
   - `dmesg | grep -iE 'dhdpci|dhd|bcmdhd|WARNING: CPU|Call trace|BUG_ON'`
   - `lsmod | grep -E 'dhdpci|bcmdhd'`
   - `wpa_cli status` / `ip link show wlan0`
   - 判断是否仍有无符号不匹配、`__local_bh_enable_ip` WARNING 或固件加载失败；如有，保留 `/flash/boot-trace/` 与 `dmesg`。
3. 若再次异常重启：确认 `/flash/boot-trace/pstore-<boot#>/` 是否出现 `console-ramoops`/`dmesg-ramoops` 文件，并回传该目录；这是 R265 新增的 panic 现场抓取。
4. 运行 `sh /usr/lib/coreelec/dune-selftest.sh`，确认 `FAIL=0` 且 R261 DHD 项按版本判定通过（`101.*` PASS，`103.*` FAIL）。

## 5. 产物回执

构建完成后回填：

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta110.tar` | 待填 | 待填 |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta110-Generic.img.gz` | 待填 | 待填 |
| 镜像内 `dhdpci.ko` | 待填 | 待填 |

## 6. 应急说明

已提供离线恢复包 `Dune-HD-Pro-Vision-4K_1.0.1R1beta109-hotfix2.tar`（beta109 SYSTEM 换回 103 预编译模块 + pstore 早抓取），仅用于当前无法进入系统的设备先行恢复；恢复后仍需升级 WB 构建的 beta110 完成最终修复与 0 警告验收。

## 7. R266 追加（beta110 需重建 Kodi / libudfread / libbluray）

真机日志发现《堕落2：死点 (2026)》（Emby 15045，73.9GB `.bluray.iso`）没有 `BDMV/index.bdmv`（非标 ISO），Kodi `DVDFactoryInputStream` 按 index 判断蓝光失败后误走 DVD 分支报 `VIDEO_TS.IFO failed`。仓库新增：

- `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-134-r266-bluray-iso-without-index.patch`（主修复：index 缺失且存在 `BDMV/PLAYLIST/*.mpls` 时交 libbluray 按 PLAYLIST 起播；连 mpls 都没有时取最大 `BDMV/STREAM/*.m2ts` 走 CDVDInputStreamFile）
- `packages/multimedia/libudfread/patches/libudfread-01-case-insensitive-bdmv.patch`
- `packages/multimedia/libbluray/patches/libbluray-69-udfread-case-insensitive-bdmv.patch`

因此 beta110 构建除 `ap6xxx-aml` 外，必须重新编译 **Kodi**（套用编号 134 补丁，确认补丁实际命中 `DVDFactoryInputStream.cpp`）、**libudfread** 与 **libbluray**（libbluray 使用内嵌 `contrib/libudfread`，两个包都要重编），并重新链接/打包镜像。真机复测项追加：

1. 播放 Emby 15045《堕落2：死点 (2026)》：有 `*.mpls` 时日志出现 `DVDFactoryInputStream: BDMV/index.bdmv missing, using BDMV/PLAYLIST layout` 与 `CDVDInputStreamBluray::OpenStream - opening ISO stream`（libbluray 日志 `Possible incomplete BluRay image detected. No menu support.`）；若只有 `*.m2ts`，日志出现 `DVDFactoryInputStream: no BDMV/PLAYLIST in ..., falling back to largest BDMV/STREAM m2ts <文件>` 并进入 mpegts 播放。两种情况都不再出现 `DVDOpenFileUDF:UDFFindFile /VIDEO_TS/VIDEO_TS.IFO failed`。
2. 对照复测 15088《速度与激情8》标准蓝光 ISO 仍正常起播；再抽测一部 DVD ISO 确认仍走 dvdnav。
3. 跑 `dune-selftest v6.9`，确认 R262 续播按钮显隐为 PASS、FAIL=0。
