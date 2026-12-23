# beta80 构建回执（WB · R215–R219 + R220 额外复测与修复，增量编译，暂不发布）

日期：2026-12-23
版本：`1.0.1R1beta80`
源码基线：`ea7fe7cbfc`（R215–R219 共 9 个提交；R220 本地工作区改动见 §二）
皮肤：`2.0.0~rc166`（不变） · dune-control：`1.0.15` · FilteredMovies：`1.6.7` + 补丁 `0001→0008` · Kodi 补丁：`101.50→111+dovi` · dune-selftest：`v5.3`（SHA `5ab89889...02588`） · DTB：`a269f5ad...0553`（R219）
cache：`cache/incremental-beta80-20261223/`（清理清单 `cleanup-manifest.txt`，全套编译/门禁/两遍复测日志在该目录）
构建方式：**增量编译**（清 6 个受影响包 stamp + 解压树重装，其余 230+ 包复用；保留 `sources/` 与 ccache）

## 一、拉取与代码升级

- GitHub 官方 IP SSH 快进合并 `f693aa1f6b`→`ea7fe7cbfc`（9 个提交，无分叉）：
  - R215 `c71388992a`：Emby FastVFS 单层缓存 + 黑边扫描重复会话 + 日志降噪（Kodi 补丁 110 / FilteredMovies 0008 / beta76）
  - R216 `7fa16d8d80`：device-guard `/flash` 只读注册、OSD 更多 9 行、插件信息页、super 并发锁/超时、AC3 手动写入（beta77）
  - R217 `08b5511047` + `d9d62d7e37` + `259051f472`：旧 filteredmovies 彻底清理、CoreELEC-settings 关机 5s 收尾（beta78）
  - R218 `27c86dee86`：Kodi UPower/JSONRPC 降噪（补丁 111）、audio-hotplug 去逐项 rpc_skip、evrepeat 补丁（beta79）
  - R219 `ea7fe7cbfc`：DTB 6 处启动日志降噪（aucpu 禁用 / UART_B 门控 / vad 采样率 / eqdrc 引用 / io_hiu_base 映射 / amlvecm 属性，beta80）
- 版本单点 `options` 为 `DUNE_RELEASE_TAG="1.0.1R1beta80"`；`release-notes-1.0.1R1beta76`…`beta80` 均已随源码合入。
- R215–R219 交接单（`docs/wb-followup-R215.md`…`R219.md`）与修复报告（`docs/fix/R215_*`…`R219_*`）均已核对。

## 二、本轮额外复测与缺陷修复（R220）

1. **检出并修复真实编译缺陷**：`compile_check_all.sh` 首轮 33/34，`EmbyFile.cpp:161` 报 `'CFastCurlFile' in namespace 'XFILE' does not name a type`。根因是 R215 补丁 110 在 `CEmbyFile::IsFastVFS()` 误给全局命名空间的 `CFastCurlFile` 加了 `XFILE::` 前缀（R215 交接单 §四已注明未在本机交叉编译完整 Kodi 镜像，故未被拦截）。已改为 `dynamic_cast<CFastCurlFile*>(m_file.GetImplementation())`，并在 `scripts/smoke-test-dune` R215 断言块加两条回归门禁（必须出现正确写法、不得出现 `XFILE::CFastCurlFile`）。修复后 `compile_check_all` 34/34 通过，kodi.bin 符号 `_ZNK5XFILE9CEmbyFile9IsFastVFSEv` 确认真实编入。
2. **新增自研代码与插件源码专项复测**：新增 `scripts/audit-extra-scope.sh`（755），覆盖 FilteredMovies 8 补丁 `git apply` 零 fuzz + 15 个插件 Python + 8 个插件 XML + R215 `defaultcontrol=10`、自研 Python `ruff F,E9`、自研 XML 88 个良构、Ant 全家桶、R219 DTB 属性反编译、aarch64 ASan；`scripts/lint-scope.txt` 补齐 `tools/emby-r146/compile_check_dvl5.sh` 与新脚本。
3. **两遍复测**：连续两轮 × 10 项 = **20/20 全绿**（`lint.sh -v`、`asan-aarch64.sh`、`ant-full`、`verify-skin-clean.py`、`skin_button_contract.py`、`compile_check_all.sh`、`emby-r146/run_tests.sh`、两个 FastVFS harness、`audit-extra-scope.sh`）。日志见 `cache/incremental-beta80-20261223/retest-round1/`、`retest-round2/`。
4. 编译前 `smoke-test-dune` 4 项 FAIL 全部为「beta80 镜像尚未生成」的镜像依赖断言，增量编译后归零（PASS=443 FAIL=0 SKIP=29）。
5. R220 详细报告：`docs/fix/R220_extra_audit_and_fix.md`。

## 三、增量编译清理策略

- 清理前证据留档 `cache/incremental-beta80-20261223/cleanup-manifest.txt`。
- 删除以下 6 个包的 `.stamps/<pkg>` 与 `build/<pkg>-*` 解压树，强制重装：
  `kodi`（补丁 110/111）、`evrepeat`（R218 补丁）、`kodi-addon-filteredmovies`（0008 + stale-cleanup）、`dune-control`（1.0.15）、`dune-features`（device-guard/audio-hotplug/dune-selftest）、`CoreELEC-settings`（R217 关机补丁）。
- 保留：其余 230+ 包 stamp、`sources/`（3.0G）、ccache。
- DTB：`projects/Amlogic-ce/devices/Amlogic-ng/bootloader/release` 从 `3rdparty/bootloader/dtb.img` 复制最新 DTB（87362 B，sha256 `a269f5ad...0553`），无需重编内核；确认未沿用 beta75 的 87206 B 旧 DTB。

## 四、编译与产物

| 步骤 | 结果 |
|---|---|
| `scripts/image release` | rc=0，16m15s，Squashfs 241757.76 KB（236.09 MB），0 error |
| `scripts/image mkimage` | rc=0，1m02s，tar / img.gz / system / kernel 全生成 |

| 产物 | 大小 | SHA-256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta80.tar` | 258M | `a5188a1f7c19699ac706962c7cfae2c2e186efe3371c952d59fd29ef377f1f76` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta80-Generic.img.gz` | 236M | `54987e858840bbb475a51742ee9551d2dcc73ec687967eed16c41335f955bbe6` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta80.system` | 237M | — |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta80.kernel` | 19M | — |
| `3rdparty/bootloader/dtb.img` | 87362 B | `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553` |

## 五、安装树/镜像校验

- `image/system/etc/os-release`：`VERSION="1.0.1R1beta80"`。
- `image/system/etc/release-notes` 首行：`1.0.1R1beta80（皮肤 2.0.0~rc166，dune-control 1.0.15，dune-selftest v5.3）`。
- `kodi.bin`（SHA `1efaa8e0...ffe`）：符号 `_ZNK5XFILE9CEmbyFile9IsFastVFSEv`、`_ZNK19CDVDInputStreamFile9IsFastVFSEv` 存在（R215 补丁 110 已修复并编入）；字符串 `skip Bluray ISO cache`、`skipping Emby/FastVFS active-area scan`、`Deferring type` 命中；ABI 门禁 PASS `PersistSettings=0x1288cf0 size=2576, D2=0x128bc08 size=1328`（相对 beta75 `0x12887d8` 为 R215–R218 补丁引入的正常结构变化）。
- `dune-selftest.sh`：`SELFTEST_VER="5.3"`，SHA `5ab8988946b790381fc33186d59d119371d06d29af09e41baf3b746684902588`，源码与安装树一致（R215–R219 交接单后更新，区别于 beta75 的 `0d839cfb...48275`）。
- `script.dune-control/addon.xml`：`version="1.0.15"`。
- `plugin.video.filteredmovies/.../Custom_1112_MediaSelect.xml`：`<defaultcontrol>10</defaultcontrol>`（R215 0008）。
- `/usr/lib/coreelec/filteredmovies-stale-cleanup`：存在且 755；`/usr/lib/kodi/kodi-config` 第 23–24 行含调用（R217）。
- `service.coreelec.settings/service.py` 与 `/usr/lib/coreelec/patch-r217-shutdown.py` 含 `R217_SHUTDOWN`（R217）。

## 六、构建后门禁（全绿）

| 门禁 | 结果 |
|---|---|
| `ci-local.sh` | **11/11 PASS，FAIL=0 SKIP=0**（lint / aipq-bench / skin-audit / asan-aarch64 / fastvfs-harness / fastvfs-builtin / emby-r146-tests / compile-check-all / compile-check-dvl5 / smoke / ant） |
| `smoke-test-dune` | **PASS=443 FAIL=0 SKIP=29**（beta75 为 438；R215–R219 新断言全纳入） |
| `lint.sh -v` | FAIL=0 SKIP=0（Python 46 个 / sh / cppcheck / clang-tidy / host+aarch64 ASan / kdk errors=0 warnings=0） |
| `asan-aarch64.sh` | PASS 8 组参数 |
| `compile_check_all.sh` | 9 补丁零 fuzz，**34/34 通过** |
| `audit-extra-scope.sh` | 6/6 PASS（FAIL=0 SKIP=0） |
| `verify-kdk --strict` | errors=0 warnings=0 muted=0 PASS |
| `verify-skin-clean.py` | PASS（include 58 / media 117 / 0 死项） |
| `skin_button_contract.py` | PASS 78 checks |
| `ant build.xml validate audit kdk lint` | Xerces 81 文件 PASS，BUILD SUCCESSFUL |
| `verify-kodi-bin.py`（ABI） | PASS `PersistSettings=0x1288cf0`，`D2=0x128bc08` |
| `emby-r146/run_tests.sh` | PASS=99 FAIL=0 |
| FastVFS harness 独立 / 内置 | PASS=42 FAIL=0 / PASS=68 FAIL=0 |

## 七、发布状态

- **未发布、未推送**（按用户要求「最后增量编译暂不发布」）：站点 `/workspace/firmware-site` 未改、对外更新日志 `/workspace/DuneHD-ProVision4K-更新日志.md` 未改、GitHub/Gitee 未推送、beta80 双包仅留在 `target/` 未复制到站点下载区。
- **DuneRemote v1.3.11 APK 未处理**：按用户红线「只搞固件、不搞 APK」，由用户自行提交 GitHub Release。

## 八、当前其他问题与真机验收补充

详见 `docs/fix/R220_extra_audit_and_fix.md` §六，要点：

1. **真机验收累积未执行**：beta76–beta80 五版真机验收项（R215–R219 交接单）尚未闭环，不能预先宣称真机生效。
2. **`CAMLCodec::GetPicture decoder timeout`**（beta75 `elf:[6866ms]`）：R215 去掉双层缓存后需真机确认是否消失；若复现请附播放后 `dmesg`、debug `kodi.log` 与操作时序。
3. **R219 DTB 两处根因性改动的真机风险**：`io_hiu_base` 与 `aml-audio-card,effect` 生效后需回归 HDMI/HDR/DV、PCM/直通/模拟音频；异常按 `docs/wb-followup-R219.md` 回退单属性或 `/flash/dtb.img` 备份。
4. **`android-super.py features` 首次导出约 1.2GB**：240s 上限，eMMC 读速过慢仍可能超时；后续可加缓存报告或局部读取方案。
5. **AC3 转码设置项根因待真机确认**：R216 已允许手动写入并显示 RPC 详情，需真机日志区分「设置未注册」与「设置级别/依赖」。
6. **保留的已知无害噪声**：T9015 DAPM route 8 条、TDM I2SIn CLK 重复注册、film grain 编译分支、ion fb/secure、USB port2 重试、DHD/Pcie 首轮加载、systemd/udev/NFS 用户态噪声；selftest v5.3 已归类。
7. 站点与更新日志 beta80 段、真机回归矩阵增补、DuneRemote Release 均留待用户授权发布后执行。

> 本回执为构建事实记录，重要决策请经专业人员核验；固件为 beta 版，稳定后再发布 1.0.1R1。
