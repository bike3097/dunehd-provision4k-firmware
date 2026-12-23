# BETA81 构建回执（R221 双层缓存判据单一权威化）

日期：2026-12-23  
版本：`1.0.1R1beta81`（皮肤 2.0.0~rc166，dune-control 1.0.15，dune-selftest v5.3）  
HEAD：待提交（本回执与 R221 补丁/文档同批提交）  
关联：`docs/fix/R221_dual_cache_arbiter.md`、`docs/wb-followup-R221.md`、`docs/fix/BETA80_WB_BUILD_RECEIPT.md`

## 一、本轮目标与结论

针对用户「双缓存问题，定位处理，看看有没有彻底修复……检查源码 vfs 相关代码是否有第二个相同功能，冲突出现的问题，如果是采取移除和优化」：

- **定位结论**：R211/R215 已在运行时旁路 `CBlurayIsoCache`，但判据分散在 `File.cpp`/`CDVDInputStreamFile::IsFastVFS()`/`CEmbyFile::IsFastVFS()` 三处且逐层硬编码，新增包装层即漏判复发（beta75 已实测复现）。源码 VFS 中确有第二套同功能缓存：`CBlurayIsoCache`（ISO 页缓存）与 `CFileCache`/`CDoubleCache`（通用文件缓存）。
- **措施**：新增补丁 112，移除判据分裂、优化为递归穿透单一权威判据 + ISO 缓存创建前二次复核；**保留** `CBlurayIsoCache`/`CFileCache` 类，确保本地/SMB 非 FastVFS 源与 Kodi 上游调用方零回归。详见 `docs/fix/R221_dual_cache_arbiter.md`。

## 二、代码改动

| 文件 | 改动 |
|---|---|
| `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-112-r221-single-fastvfs-arbiter.patch` | 新增：5 文件，`EmbyFile` 暴露 `GetInnerFile()`；`IsFastVFS()` 递归穿透 `CFileCache`/`CEmbyFile`（深度上限 8）；`File.cpp` 旁路 `emby://`；`OpenStream` 二次复核 |
| `tools/emby-r146/compile_check_all.sh` | 补丁序列 9→10，纳入 `P_R221` 零 fuzz 应用与 `--patch "$P_R221"` 编译检查 |
| `scripts/smoke-test-dune` | 新增 R221 断言块；版本点断言 beta80→beta81 |
| `projects/Amlogic-ce/devices/Amlogic-ng/options` | `DUNE_RELEASE_TAG` `1.0.1R1beta80`→`1.0.1R1beta81` |
| `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta81` | 新增，继承 beta80 并追加第四节 R221 本版重点 |
| `docs/fix/R221_dual_cache_arbiter.md` | 新增系统化定位/修复/验证/移交报告 |
| `docs/wb-followup-R221.md` | 新增交接单与真机验收矩阵 |
| 本回执 | 新增 |

## 三、验证证据

### 3.1 补丁与编译检查
- 补丁 112 对权威基线（9 补丁之上）`patch -p1 --fuzz=0 --batch` 零 fuzz；10 补丁序列 `REJ=0`。
- `compile_check_all.sh`：34/34 真实交叉 flags 编译检查通过（`File.cpp`、`DVDInputStreamFile.cpp`、`DVDInputStreamBluray.cpp`、`EmbyFile.cpp` 全部 OK）。

### 3.2 两遍全家桶复测（20/20 全绿）
`lint.sh -v`（aarch64 ASan + cppcheck/clang-tidy/Python/sh 全家桶）、`asan-aarch64.sh`、`ant-full`、`verify-skin-clean.py`、`skin_button_contract.py`、`compile_check_all.sh`、`run_tests.sh`、`fastvfs-harness`（独立+内置）、`audit-extra-scope.sh` —— 连续两轮 × 10 项全部 rc=0。

### 3.3 增量编译
- 清理：仅 `kodi` stamp + 解压树；其余 230+ 包 stamp、`sources/`、ccache 复用。清单 `cache/incremental-beta81-20261223/cleanup-manifest.txt`。
- `scripts/image release` rc=0（16m03s，236.09MB）；`scripts/image mkimage` rc=0（1m21s）。
- 安装树 `os-release` `VERSION="1.0.1R1beta81"`；`release-notes` 首行 beta81。
- `kodi.bin` SHA `0e0d613099b4b1f453a8d4b0f4f8d8892dac8c469a162424ce22dc14fd7e1f0c`（beta80 为 `1efaa8e0...ffe`）；符号 `CDVDInputStreamFile::IsFastVFS()`、`XFILE::CEmbyFile::GetInnerFile()`、`XFILE::CEmbyFile::IsFastVFS()` 存在；关键字符串 `skip Bluray ISO cache`、`ISO direct-range mode active`、`skipping Emby/FastVFS active-area scan` 命中；ABI 门禁 `PersistSettings=0x1288d70 size=2576, D2=0x128bc88 size=1328` PASS。

| 产物 | SHA-256 |
|---|---|
| `1.0.1R1beta81.tar`（258M） | `4320e3675c931f1b0804f96fdd1ec9ba8f8adc26681e44175864528ea4f9c0db` |
| `1.0.1R1beta81-Generic.img.gz`（236M） | `cee21039fab7e7866786dbabd2fec8d24fbd59173feddfb8dc87a3a6f98440b5` |
| `dtb.img`（R219，未变） | `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553` |

### 3.4 构建后门禁
- `ci-local.sh` 11/11 PASS，FAIL=0 SKIP=0。
- `smoke-test-dune` **PASS=444 FAIL=0 SKIP=29**（beta80 为 443，+1 为 R221 断言）；R221 判据 PASS。
- `audit-extra-scope.sh` 6/6 PASS；`verify-kdk --strict` errors=0 warnings=0；skin-clean 与 button contract PASS。
- 完整日志缓存于 `cache/incremental-beta81-20261223/`。

## 四、当前其他问题与真机验收补充

1. **真机验收累积未执行**：beta76–beta81 六版真机验收项（R215–R221 交接单）尚未闭环，不能预先宣称真机生效。本轮 R221 重点与移交豆包清单见 `docs/wb-followup-R221.md`。
2. **`CAMLCodec::GetPicture decoder timeout`（是否彻底消失待真机确认）**：R221 已从判据层面结构性杜绝 FastVFS 路径叠加第二套 ISO 缓存；但 beta75 的 `elf:[6866ms]` 是否随 R215+R221 消失仍需真机确认。若仍复现，需附播放后 `dmesg`、debug 级 `kodi.log` 与操作时序，转解码/显示链路定位（不再归因 VFS 双层缓存）。
3. **R219 DTB 两处根因性改动真机风险**：`io_hiu_base` 与 `aml-audio-card,effect` 生效后需回归 HDMI/HDR/DV、PCM/直通/模拟音频；异常按 `docs/wb-followup-R219.md` 回退。
4. **保留的已知无害噪声**：T9015 DAPM route 8 条、TDM I2SIn CLK 重复注册、film grain、ion fb/secure、USB port2 重试、DHD/Pcie 首轮加载、systemd/udev/NFS 用户态噪声；selftest v5.3 已归类。
5. **DuneRemote APK 未处理**：按红线「只搞固件、不搞 APK」，v1.3.11 APK 由用户自行发布。
6. **站点与对外更新日志**：按本轮要求「最终增量编译推送源码」，仅推送源码与发布说明，未改 `/workspace/firmware-site` 与 `/workspace/DuneHD-ProVision4K-更新日志.md`；站点/更新日志 beta81 段留待授权发布后执行。

## 五、移交豆包

真机验收矩阵与回退方法已写入 `docs/wb-followup-R221.md`，移交豆包执行；重点为 Emby ISO 单层缓存、`CAMLCodec::GetPicture decoder timeout` 闭环、MKV 单会话、本地/SMB ISO 无回归，以及 beta76–beta80 累积回归。

> 本回执为构建事实记录，重要决策请经专业人员核验；固件为 beta 版，稳定后再发布 1.0.1R1。
