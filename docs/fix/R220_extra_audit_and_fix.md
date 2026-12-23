# R220 额外新增复测（自研代码 + 插件源码）与缺陷修复报告

日期：2026-12-23
范围：R215–R219（beta76→beta80）合入后的全量静态/动态复测；目标版本 `1.0.1R1beta80`
输入：GitHub 远端 `ea7fe7cbfc`（R215–R219 共 9 个提交），本地基线 `f693aa1f6b`（beta75）
关联：`docs/wb-followup-R215.md` … `docs/wb-followup-R219.md`、`docs/fix/BETA80_WB_BUILD_RECEIPT.md`

## 一、结论速览

| 项 | 结果 |
|---|---|
| 检出真实代码缺陷 | **1 处**：Kodi 补丁 110 `EmbyFile.cpp:161` 误用 `XFILE::CFastCurlFile`（该类定义于全局命名空间），导致 `compile_check_all` 34 个受检文件中 33/34 通过、EmbyFile.cpp 编译失败。已修复为 `CFastCurlFile*`，并补 smoke 回归断言。 |
| 额外新增复测 | 新增 `scripts/audit-extra-scope.sh`，覆盖 FilteredMovies 8 补丁零 fuzz + 15 个插件 Python + 8 个插件 XML、自研 Python `ruff F,E9`、自研 XML 88 个良构、Ant 全家桶、R219 DTB 属性反编译、aarch64 ASan；`scripts/lint-scope.txt` 补齐 `compile_check_dvl5.sh` 与新脚本。 |
| 两遍复测 | 连续两轮 × 10 项 = **20/20 全绿**（详见 §四）。 |
| 门禁冒烟 | 编译后全绿（见 `BETA80_WB_BUILD_RECEIPT.md`）。 |
| 发布 | **未发布、未推送**（按用户要求「最后增量编译暂不发布」）。 |

## 二、检出缺陷与修复

### 2.1 Kodi 补丁 110 `CFastCurlFile` 命名空间误用（真实编译错误）

- **现象**：`bash tools/emby-r146/compile_check_all.sh` 首轮 `===== 编译检查: 33/34 通过 =====`，`xbmc/filesystem/Emby/EmbyFile.cpp:161:30: error: 'CFastCurlFile' in namespace 'XFILE' does not name a type; did you mean 'CCurlFile'?`
- **根因**：权威基线 `kodi-e0614d7a...` 中 `FastCurlFile.h` 定义的 `class CFastCurlFile : public XFILE::IFile` 位于**全局命名空间**（补丁 101.50 引入）。R215 补丁 110 在 `DVDInputStreamFile.cpp` / `ActiveAreaDetector.cpp` 均正确使用 `CFastCurlFile`，唯独 `EmbyFile.cpp` 新增的 `CEmbyFile::IsFastVFS()` 写成 `XFILE::CFastCurlFile*`。R215 交接单 §四已注明「未在本机交叉编译完整 Kodi 镜像」，故该错误一直未被构建机门禁拦截。
- **修复**：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-110-r215-emby-fastvfs-playback.patch` 中 `dynamic_cast<XFILE::CFastCurlFile*>(m_file.GetImplementation())` → `dynamic_cast<CFastCurlFile*>(m_file.GetImplementation())`。
- **回归门禁**：`scripts/smoke-test-dune` R215 断言块新增两条——必须出现 `dynamic_cast<CFastCurlFile*>(m_file.GetImplementation())`、不得出现 `XFILE::CFastCurlFile`。
- **验证**：修复后 `compile_check_all.sh` rc=0，`===== 编译检查: 34/34 通过 =====`；增量编译中 kodi.bin 实际交叉编译通过（见回执）。

### 2.2 编译前 smoke 4 项 FAIL 的定性

首轮编译前 `smoke-test-dune` 报 `PASS=435 FAIL=4 SKIP=29`，4 项 FAIL 全部为「beta80 镜像尚未生成」的镜像依赖断言：
1. `release-notes 内容非 1.0.1R1beta80`（安装树仍为 beta75）
2. `升级包缺失`
3. `固件包缺失`
4. `镜像 os-release 版本非 1.0.1R1beta80`

非代码缺陷；增量编译出 beta80 镜像后全绿（见回执 §五）。

## 三、额外新增复测范围

`scripts/audit-extra-scope.sh`（新增，755）与 `scripts/lint-scope.txt` 补齐后，本轮「自研代码 + 插件源码」额外复测覆盖：

| 维度 | 覆盖内容 |
|---|---|
| 自研 C / aarch64 ASan | `cppcheck` / `clang-tidy` / host ASan+UBSan / `asan-aarch64.sh`（8 组参数，qemu-aarch64 静态 sanitizer） |
| Python 全家桶 | `py_compile` / `pyflakes` / `flake8` / `pylint` / `black --check` / `mypy`（`lint.sh`）；额外 `ruff --select F,E9` 真实错误子集 |
| sh 全家桶 | `bash -n` / `dash -n` / `shellcheck -S warning`（`lint.sh`，覆盖 70+ 自研脚本） |
| 插件源码 | FilteredMovies 8 补丁 `git apply` 零 fuzz（含 0002 二进制 diff）+ 15 个 Python 编译/pyflakes/ruff + 8 个 XML 良构 + R215 `defaultcontrol=10` 断言；emby4/jellyfin 插件配置 XML 良构 |
| XML 全家桶 | Ant Xerces `validate`（81 皮肤 XML）+ `skin_audit.py` + `verify-skin-clean.py` + `skin_button_contract.py`（78 checks）+ `verify-kdk` + 自研 XML 全集 88 个 ElementTree 良构 |
| Ant | `ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint` |
| Kodi C++ 补丁链 | 9 补丁（101.50→102→105→106→107→108→109→110→111）零 fuzz + 34/34 真实交叉 flags 编译检查 |
| DTB | `dtb.img` 与单板 DTB 一致 + `dtc` 反编译核验 R219 六处属性 |

说明：第三方插件源码（`emby4`/`jellyfin`/`skin-deps` 等上游原样文件）按既定边界只做 XML 良构校验，不改上游文件；`ruff` 全默认规则的 324 条多为风格现代化建议（历史报告已定性真实缺陷 0），故仅以 `F,E9` 真实错误子集作为门禁。

## 四、两遍复测结果

连续两轮 × 10 项（日志：`cache/audit-r220-20261223/retest-round1/`、`retest-round2/`）：

| 项 | Round 1 | Round 2 | 关键统计 |
|---|---|---|---|
| `lint.sh -v` | PASS rc=0 | PASS rc=0 | FAIL=0 SKIP=0；Python 46 个、kdk errors=0 warnings=0 |
| `asan-aarch64.sh` | PASS rc=0 | PASS rc=0 | 8 组参数 |
| `ant-full` | PASS rc=0 | PASS rc=0 | Xerces 81 文件、audit/kdk/lint 全过 |
| `verify-skin-clean.py` | PASS rc=0 | PASS rc=0 | include 58 / media 117 / 0 死项 |
| `skin_button_contract.py` | PASS rc=0 | PASS rc=0 | 78 checks |
| `compile_check_all.sh` | PASS rc=0 | PASS rc=0 | 34/34 通过，9 补丁零 fuzz |
| `emby-r146/run_tests.sh` | PASS rc=0 | PASS rc=0 | PASS=99 FAIL=0 |
| `fastvfs-harness/build_and_run.sh` | PASS rc=0 | PASS rc=0 | PASS=42 FAIL=0 |
| `fastvfs-harness/build_and_run_builtin.sh` | PASS rc=0 | PASS rc=0 | PASS=68 FAIL=0 |
| `audit-extra-scope.sh` | PASS rc=0 | PASS rc=0 | 6 子项 0 FAIL 0 SKIP |

## 五、增量编译与构建后门禁摘要

- 清理 6 个受影响包（kodi / evrepeat / kodi-addon-filteredmovies / dune-control / dune-features / CoreELEC-settings）的 stamp 与解压树，其余 230+ 包复用；保留 `sources/` 与 ccache。清单：`cache/incremental-beta80-20261223/cleanup-manifest.txt`。
- `scripts/image release`：rc=0，16m15s，文件系统 236.09MB；`scripts/image mkimage`：rc=0，1m02s。
- `kodi.bin` 含 `_ZNK5XFILE9CEmbyFile9IsFastVFSEv`（补丁 110 修复后真实编入）、`skip Bluray ISO cache`、`skipping Emby/FastVFS active-area scan`、`Deferring type`；ABI `PersistSettings=0x1288cf0` PASS。
- 构建后 `ci-local.sh`：11/11 PASS，FAIL=0 SKIP=0；`smoke-test-dune` **PASS=443 FAIL=0 SKIP=29**；`audit-extra-scope.sh` 6/6 PASS；`verify-kdk --strict` errors=0 warnings=0；`verify-skin-clean.py` 与 `skin_button_contract.py`（78 checks）PASS。
- 完整数据见 `docs/fix/BETA80_WB_BUILD_RECEIPT.md`；所有日志缓存于 `cache/incremental-beta80-20261223/`。

## 六、当前其他问题与遗留项（补充）

1. **真机验收累积未执行**：beta76–beta80 共 5 个版本的真机验收项尚未闭环（R215 Emby ISO 单层缓存与 MKV 单会话、R216 device-guard 只读 `/flash` 注册/OSD 更多 9 行/插件信息页/super 并发锁/AC3 手动写入、R217 旧 filteredmovies 自动清理/关机 5s 收尾、R218 UPower/JSONRPC/audio-hotplug/evrepeat 降噪、R219 DTB 六处改动后 HDMI/HDR/DV/音频回归）。尚不能预先宣称这些修复在真机生效。
2. **`CAMLCodec::GetPicture decoder timeout`（未完全闭环）**：beta75 真机 22:00:25 出现 `elf:[6866ms]`，与 `CBlurayIsoCache` 双层缓存 churn 和音频切换后的 1 次 FastVFS worker reset 同时出现。R215 去掉双层缓存后是否彻底消失需真机确认；若复现请附播放结束后立即采集的 `dmesg`、debug 级 `kodi.log` 与操作时序。
3. **R219 DTB 两处根因性改动的真机风险**：`io_hiu_base` 从 0 改为 `0xfe000000..+0x4a0` 后 amvecm/vlock 原先失败的 HHI 读写会真正执行；`aml-audio-card,effect=<0x118>` 生效后会初始化 EQ/DRC 模块并注册 kcontrols。二者需真机回归 HDMI 输出、HDR/DV、PCM/直通/模拟音频；异常时按 `docs/wb-followup-R219.md` 回退单属性或 `/flash/dtb.img` 备份。
4. **`android-super.py features` 首次导出耗时**：约 1.2GB 多段镜像，240s 为安全上限；真机 eMMC 读速过慢仍可能超时。后续可加「成功后缓存报告 + 手动刷新」或改为只提取 build.prop / 权限 XML 的局部读取方案。
5. **AC3 转码设置项根因待真机确认**：`Settings.GetSettingValue(audiooutput.ac3transcode)` 若真机仍返回错误，R216 已改为允许手动写入并展示 RPC 原始返回；需真机日志区分「设置未注册」还是「设置级别/依赖」问题。
6. **保留的已知无害噪声**：T9015 DAPM route 8 条（驱动 V2 bug）、TDM `I2SIn CLK` 重复注册、film grain 编译分支打印、ion fb/secure 缺失、USB port2 重试、DHD/Pcie 首轮加载失败、systemd/udev/NFS 用户态噪声；selftest v5.3 已归类，不靠删 DTB 节点安全消除。
7. **DuneRemote APK 未处理**：按用户红线「只搞固件、不搞 APK」，v1.3.11 APK 由用户自行提交 GitHub Release；本轮未构建、未发布、未推送任何 APK。
8. **本轮未发布、未推送**：按用户要求「最后增量编译暂不发布」，beta80 仅本地增量编译与门禁验证，未改站点、未改对外更新日志、未推送 GitHub/Gitee。
