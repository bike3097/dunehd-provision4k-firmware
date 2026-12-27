# R263 / beta108 门禁与推送记录

- 日期：2026-12-27
- 版本：`1.0.1R1beta108`（分支 `coreelec-21-cpm`，源码审计修复，未 WB 构建）
- 基线：`ea357d3cdd`（beta107 WB 回执回填）

## 一、门禁结果（连续两轮）

环境说明：本机缺系统 PATH 中的 aarch64 交叉工具链、Ant 与 dtc；审计时通过 `/tmp/r263-tools` 包装调用 `/home/user/.local/crossroot` 内的 aarch64 gcc/qemu（`AARCH64_SYSROOT=/home/user/.local/crossroot`），通过 `/home/user/.build/dtc` 提供 dtc；不改仓库脚本默认行为。

| 检查 | 第 1 轮 | 第 2 轮 | 说明 |
|---|---|---|---|
| `scripts/lint.sh -v` | **FAIL=0 SKIP=0** | **FAIL=0 SKIP=0** | Python 52、Shell 65、C 1；py_compile/pyflakes/flake8/pylint/black/mypy、bash -n/dash -n/shellcheck -S warning、cppcheck/clang-tidy、host + aarch64 ASan+UBSan 各 8 组、kdk 3.4.0 strict errors=0 warnings=0 muted=0 |
| `scripts/audit-extra-scope.sh` | **FAIL=0 SKIP=1** | **FAIL=0 SKIP=1** | FilteredMovies 10 补丁源码 / 自研 ruff F,E9 / 88 XML 良构 / DTB / aarch64 ASan PASS；SKIP=Ant 未安装（本机无 ant 可执行文件） |
| `scripts/smoke-test-dune` | **PASS=367 FAIL=0 SKIP=113** | **PASS=367 FAIL=0 SKIP=113** | SKIP=未检测到 WB 镜像/target 构建产物的镜像级判据；R263 新增块 PASS |
| `scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz` | **PASS** | **PASS** | 10 补丁应用 + 15 Python + 8 XML + 全家桶/单测全通过 |
| Python 单测（独立执行） | **PASS** | **PASS** | `tools/dune-control-r207/test_p1.py` 15 tests OK；`r208/test_p2.py` 11 tests OK；`r242/test_emby_switch.py` OK；`r243/test_volume_curve.py` OK；`r244/test_audit_today.py` OK |
| Emby C++ mock 单测 | **PASS=99 FAIL=0** | **PASS=99 FAIL=0** | 干净 patched Kodi 树 + rapidjson 头；另以 `-fsanitize=address,undefined` 编译运行同套 99 项通过（`EMBY_ASAN_RC=0`） |
| 32 Kodi 补丁干净基线应用 | **32/32，0 `.rej/.orig`** | 同左（逐次重新解包复验） | 干净 `kodi-dune.tar.gz`（`xbmc-e0614d7a...`）按序 `patch -p1 --fuzz=0 --batch`；补丁 104 头文件 hunk 校验通过，`BitstreamIoWriter.cpp` 独立 g++ 编译通过 |
| 独立编译检查（可用宿主头文件） | **19/47 通过** | — | 其余 28 个仅缺 libav/libinput/libcdio/dbus/Python 开发头或宿主 libcurl 7.81<7.83；非源码错误，WB 完整交叉构建树执行 `compile_check_all.sh`（32 补丁、47/47） |
| 自研 C++ cppcheck 专项 | **0 error / 0 warning** | — | Emby 5 文件 + FastCurlFile + StreamFast/CurlBuffer/FastVFSCompat；15 条 style 建议仅 useStlAlgorithm/variableScope（非缺陷，未改业务逻辑） |
| `scripts/ci-local.sh`（带交叉工具链/EMBY_SRC_DIR） | **FAIL=0 SKIP=5** | — | PASS: lint / aipq-bench / skin-audit / asan-aarch64 / emby-r146-tests / smoke；SKIP: fastvfs-harness、fastvfs-builtin（宿主 libcurl 7.81 过旧）、compile-check-all、compile-check-dvl5（本机无 WB 构建目录）、ant（未安装） |
| XML 良构（lxml + ElementTree） | **0 失败** | — | 自研 88 XML + FilteredMovies 8 XML；无重复属性/坏实体；kdk strict 0/0/0；skin_audit / verify-skin-clean / skin_button_contract 78 项 PASS |
| `git diff --check -- ':!*.patch'` | **0** | — | 仅 patch 上下文空行按 unified diff 需保留单空格，不纳入 whitespace 门禁 |

## 二、关键文件 SHA256

```text
e7d8645bddc722da07fd65a4275e8e1c74f471052cf7901c1477658ecaeb4d2b  packages/addons/script/dune-control/state_store.py
ad74233c06384bef84ba33bdbf89b836b20f998ab2c268182140ff5429ee8cf7  packages/addons/script/dune-control/package.mk
6a2b0448c5bf48e892744da580de0be355b7c1285888ac228699e4f100efa346  projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh
7712bbb7cc8907170e1dd7717db6d3ac8b2374172567d62adc1af3166b0b51b1  scripts/skin_button_contract.py
f8cee41983dccfd24802a62e0f702d1e32ec2f9632ec7a96eb63faf5697fb803  scripts/skin_xml_expand.py
66b0e54bc0891cdaacd6deee10820c71e7a3f5e3560b187103393a5930c2b4d8  projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-104-fix-dovi-rpu-writen-uint64.patch
a0fca138bc6965a5f8c092c6265cda7c8491c050a78f9ef3b937d7c74df898ac  scripts/lint-scope.txt
0d85adeeb7c57208fe5786a26b1ccbdcfd5a69bec6835269bb04c29a5f13d4cc  scripts/smoke-test-dune
97ba4e8c027b27dcd10b57a440e95e45941b7c46be720927fa1b96a1f65a13c9  projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta108
4eb54131acce34519830917cde72decea60d9eb294bc7af270ef00630c86ae3d  docs/fix/R263_code_audit.md
b6cf2a1cd64f9a28aea7b809fe510774ee7e65caca7c5d228fd91357938ead04  docs/wb-followup-R263.md
```

## 三、推送

- 固件仓库：`coreelec-21-cpm` 源码审计提交 `cdeb0e41b8`（R263 / beta108），随后回填本记录并推送 `origin`。
- 当前已发布镜像仍为 beta107（WB 构建）；beta108 待 WB 按 `docs/wb-followup-R263.md` 构建并回填回执。

## 四、边界与后续

- beta108 为源码/门禁审计轮，尚未 WB 构建与真机验收；当前已发布镜像仍是 beta107。
- 本机不能完成 WB 的完整交叉编译、官方 `compile_check_all.sh` 与 Ant 检查；已用干净 Kodi 基线的 32 补丁零 fuzz + 19 个可编译单元 + 自研 C++ 99 项 ASan/UBSan mock 单测覆盖，其余由 WB 构建机复核（见 `docs/wb-followup-R263.md`）。
- 无新增真机用户可见行为，beta108 刷机后按 beta107 验收清单回归即可。
