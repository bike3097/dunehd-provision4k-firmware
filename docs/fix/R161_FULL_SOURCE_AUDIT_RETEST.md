# R161 全仓源码审计与复测报告

日期：2026-12-19
基线：`coreelec-21-cpm` HEAD `018403610c`（已 `git fetch` 确认远端无新提交）
范围：仓库全部 tracked 源码，除第三方依赖库源码仅做语法/静态扫描与归类外，项目自有/上游定制源码、脚本、补丁、配置、构建描述文件全覆盖。

## 一、覆盖清单

| 类别 | 数量 | 覆盖方式 |
|---|---:|---|
| 仓库 tracked 文件总数 | 4429 | 文件类型与归属盘点 |
| Python `.py` | 319 | Python 3.11.9 `compile()` + 全仓 pyflakes + lint 门禁 |
| Shell 脚本（`.sh` + shebang） | 343 | `bash -n`、非 bash `dash -n`、全仓 shellcheck、lint 门禁 |
| C/C++ 文件 | 37 | cppcheck + clang-tidy + ASan/UBSan + FastVFS 运行夹具 |
| `package.mk` / Makefile | 1073 | PKG_NAME 完整性、tools/pkgcheck、括号/重复函数扫描 |
| 补丁 `.patch` | 889 | 全量 unified diff 解析与 `git apply --numstat` 校验 |
| XML | 213 | Python ElementTree 全量解析 |
| JSON | 8 | 全量解析 |
| TOML | 13 | 全量解析 |
| systemd unit | 191 | 结构/段头扫描，kodi-tmpfs-log 单元核对 |

说明：`packages/addons/**/source`、`packages/addons/script/skin-deps/files/**` 等第三方/上游 addon 源码与 `tools/fastvfs-harness/src/tinyxml2.*` 属于第三方库，参与语法/静态扫描但告警按第三方案例归类，不作为本项目修复项。

## 二、本轮定位并修复的问题

### R161-1 `scripts/check-logging-convention.sh` 未设源码目录时运行报错

- 症状：脚本开启 `set -uo pipefail`，`AMDV` 仅在 `[ -d "$LINUX_DIR" ]` 内赋值；本机/CI 无 `~/linux-amlogic` 时，第 77 行 `[ -f "$AMDV" ]` 触发 `AMDV: unbound variable`，脚本退出码 1。
- 修复：脚本参数解析后先初始化 `AMDV="" DIDH="" AAUH=""`，缺失目录时后续检查安全跳过，汇总按 warning 返回 0。
- 复测：`bash scripts/check-logging-convention.sh --xbmc /tmp/no-xbmc --linux /tmp/no-linux` → `rc=0`，仅输出 2 条 warning。

### R161-2 `tools/download-cleaner` 条件判断缺少 `[ ]` 测试

- 症状：`if "${BUILD_SOURCES}" = "true" -a "${REPLACE_OLD}" = "false" ]; then` 缺少 `[`，实际执行命令 `true = true -a true = false`，`true` 恒返回 0，导致 `REPLACE_OLD=false` 时也会错误切换 `SOURCES="${NEW_SOURCES}"`。
- 修复：改为 `if [ "${BUILD_SOURCES}" = "true" -a "${REPLACE_OLD}" = "false" ]; then`。

### R161-3 `tools/download-cleaner` 待更新包列表追加错误

- 症状：`PACKAGES_TO_UPDATE+="${PACKAGE_NAME}"` 把包名拼接到数组首元素，后续 `for PACKAGE in "${PACKAGES_TO_UPDATE[@]}"` 得到的是拼接后的单个字符串，无法逐个包拉取更新。
- 修复：改为 `PACKAGES_TO_UPDATE+=("${PACKAGE_NAME}")`。

### 回归门禁

`scripts/smoke-test-dune` 新增 `34f. R161 全仓源码审计回归` 3 条断言：脚本缺失源码目录安全降级、download-cleaner 条件使用 `[ ]`、待更新包列表按数组元素追加。

## 三、全仓静态审计结果

### Python

- 319 个 `.py` 文件在 Python 3.11.9 下内存编译：**0 错误、0 SyntaxWarning**。
- 全仓 pyflakes：84 条告警 / 19 个文件，均位于未随本固件构建的第三方 addon 源码（docker/chrome/hdhomerun/sundtek/tvheadend 等）或仅未使用 import（`tools/mtstats.py` 2 条）；自研 Python 25 个文件通过 pyflakes/flake8/pylint/black/mypy。
- `scripts/check-logging-convention.sh` 运行隐患已修复并纳入 smoke。

### Shell

- 343 个 shell 候选全部通过 `bash -n`。
- 4 个 `#!/bin/sh` 脚本使用 `function f() {`（`disk-park.sh` ×2、`update-ce`、`dtb-xml.sh`），`dash -n` 报错；目标系统 `/usr/bin/sh` 由 bash 包接管，`bash -n` 全通过，不属于当前固件运行缺陷。
- 全仓 shellcheck：149 个文件共 606 条（563 warning / 43 error 级，绝大多数为上游 addon 的引号/数组/`[ -a ]` 风格告警与 shellcheck 对 `while [ : ]` 的常量误报）。自研 lint-scope 56 个脚本通过 shellcheck；本轮修复 `check-logging-convention.sh` 与 `download-cleaner` 真实逻辑问题，未改上游风格代码。

### C/C++

- 37 个文件 cppcheck：未发现自研 C 代码缺陷；告警集中在第三方 `tinyxml2`（未初始化成员、格式符 size_t 等）与宏片段 `extra_uas_entries.h`。
- `packages/sysutils/wait-time-sync/sources/wait-time-sync.c` clang-tidy 0 告警；lint 内 ASan+UBSan 8 组参数全通过。
- FastVFS 预编译夹具 `tools/fastvfs-harness/harness` + `test_server.py` 实跑：**PASS=36 FAIL=0**（206 Range / 302 / 无 Range / 慢速 / 小文件 / 边界重开 / Seek 压测）。
- 限制：宿主 libcurl 7.81.0 低于重编要求的 7.83（`curl_easy_header`），`build_and_run.sh` / `build_and_run_builtin.sh` 记 SKIP；aarch64-linux-gnu-gcc/qemu 未安装，交叉 ASan 记 SKIP。

### package.mk / 补丁 / 配置

- 1073 个 `package.mk` 全部存在且仅有一个 `PKG_NAME`，无缺失。
- `tools/pkgcheck` 12 条 FAIL 均为上游/条件函数误报：`libdovi` 为 `BUILD_FROM_SRC` 条件分支内同名函数；`syncthing` 为多行 `find ... {}` 正则误匹配；`kodi-data-ram`/`kodi-tmpfs-log`/`jre.zulu`/`inject_bl301`/`libamcodec`/`ceemmc` 为反引号引用前文已定义变量；`meson/package.mk` 存在上游历史重复 `makeinstall_host` 定义（official-coreelec 同源，本轮未改上游包定义，建议 WB 干净构建时留意）。
- 889 个 `.patch`：884 个通过 `git apply --numstat`；5 个由 GNU patch 解析通过但 `git apply` 判格式不严格（tslib/vdr/ffmpeg/media_tree/fbdev 各 1 个，`scripts/unpack` 对这些普通文本补丁走 `patch -p1`，不影响当前构建路径）。
- XML 213 个：仅 2 个解析失败：`config/addon/dummy.xml` 为 0 字节占位（预期）；`packages/addons/service/locale/source/settings-default.xml` 少一个引号为上游 locale addon 既有问题（本设备 options 未注册、不编译进镜像，历史已记录）。
- JSON 8 个：`config/noobs/os.json`、`partitions.json` 含未渲染占位符（模板，预期）。
- TOML 13 个：`packages/sysutils/v4l-utils/keymaps/kvim2.toml` 第 49 行重复键，属上游 v4l-utils 非构建目标数据。
- systemd unit 191 个：未发现语法缺失；`lircd.socket` 仅含 `[Socket]` 段属正常。

## 四、复测证据

| 门禁 | 结果 |
|---|---|
| Python 版本 | `Python 3.11.9` |
| `bash scripts/lint.sh -v` | **FAIL=0 SKIP=1**（SKIP=aarch64 交叉 ASan 工具链缺失）；Python 25 文件、Shell 56 文件、C、kdk 全 PASS |
| `bash scripts/smoke-test-dune` | **PASS=268 FAIL=0 SKIP=112**（SKIP 为无构建镜像产物判据） |
| `bash scripts/ci-local.sh` | **FAIL=0 SKIP=6**；PASS: lint / aipq-bench / skin-audit / smoke；SKIP: asan-aarch64、fastvfs-harness、fastvfs-builtin、emby-r146-tests、compile-check-all、ant |
| FastVFS 预编译夹具 | **PASS=36 FAIL=0** |
| `bash scripts/check-logging-convention.sh` 缺省源码目录 | `rc=0`，warning 2 |
| `git diff --check` | `rc=0` |

## 五、已知限制与遗留项

1. 本机缺 aarch64 交叉编译器、qemu-user、ant/JDK，且无 Kodi/Emby 构建目录，故 aarch64 ASan、Emby 单测、双补丁编译检查未在本机执行；需在 WB 构建机/真机链路继续复测。
2. 宿主 libcurl 7.81.0 低于 7.83，FastVFS 重建编译 SKIP；已用仓库内预编译 harness 完成 36 项运行验证。
3. 上游既有非阻断问题：locale addon settings-default.xml 引号、v4l-utils kvim2.toml 重复键、5 个补丁的 GNU patch/git apply 宽松度差异、meson package.mk 重复函数定义；均非本设备本次改动引入。**后续：上述 4 类问题已在 R162 全部修复并复测，详见 `docs/fix/R162_UPSTREAM_ISSUES_FIX.md`。**
4. 真机侧仍需在执行 `dune-selftest.sh` 后确认镜像级判据与 Emby/FastVFS 运行链路；本轮源码侧静态与软件门禁已全部通过。

## 六、本轮变更文件

- `scripts/check-logging-convention.sh`
- `tools/download-cleaner`
- `scripts/smoke-test-dune`
- `docs/fix/R161_FULL_SOURCE_AUDIT_RETEST.md`