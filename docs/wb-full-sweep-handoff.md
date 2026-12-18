# WB 全量检查遗留清单（自研 + 第三方 / CPM 源码，2026-12-18）

> 交接对象：WorkBuddy（构建机 + 真机）
> 范围：`coreelec-21-cpm` 分支当前 HEAD；自研脚本/工具、FastVFS 内置补丁、CPM/Kodi 修改源码、仓库内第三方 addon 源码。
> 说明：本机已完成可离线执行的静态检查、全量冒烟和本地 harness（含 ASan/UBSan）；无 ARM 交叉工具链、无 Kodi 完整构建目录、无真机，下列未解决项需 WB 在构建机/真机继续。

---

## 一、本轮已排查并修复

### 1. Python 全家桶 / 源码编译
- `scripts/lint-scope.txt` 新增 `scripts/skin_button_contract.py`（自研）、`scripts/lint.sh`、`tools/ffmpeg/gen-patches.sh`；当前门禁为 19 个 Python + 53 个 Shell + 1 个 C。
- `scripts/skin_button_contract.py` 完成 black 格式化及 pylint/mypy/flake8 修正，纳入 Python 全家桶（75 项契约仍 PASS）。
- `scripts/genbuildplan.py` 清理未使用 import；`scripts/pkgbuilder.py` 清理未使用异常变量/返回值。
- 仓库全部 313 个 `.py` 已用 `compile(..., encoding='utf-8')` + `python3 -W error` 检查：**0 语法错误、0 SyntaxWarning**。
  - 修复第三方 addon Python2 残留 print：`hdhomerun/source/resources/lib/functions.py`、`touchscreen/source/calibrate.py`。
  - 修复无效转义警告：两份 `xmlpp.py`、`nextpvr/source/addon.py`。
- 全部 105 个 `.sh` 通过 `bash -n`。

### 2. 硬编码 / 绝对路径 / 重复
- `scripts/ci-local.sh`、`scripts/smoke-test-dune`：移除 Ant 固定路径探测，统一按 `ANT_BIN` / `ANT_HOME` / `PATH` 查找；日志/临时文件使用 `mktemp`。
- `tools/fastvfs-harness/build_and_run.sh`、`tools/fastvfs-p2/compile_check.py`：使用临时目录/仓库相对输出，支持环境变量覆盖；端口统一由 `FASTVFS_HARNESS_PORT` 传递。
- `scripts/lint.sh`、`scripts/asan-aarch64.sh`：临时文件改用 `mktemp`。
- `tools/ffmpeg/gen-patches.sh`：修复 shellcheck 的 `cd` 引用/失败检查告警。
- `FastCurlFile.cpp`：删除 `IsEmbyVideoEndpoint` 中逻辑重复的条件；析构显式限定 `CFastCurlFile::Close()`；缓存指针加 const。
- `FastVFSCompat.{h,cpp}` 与生成器 `gen_kodi_curlbuffer.py`：URL 脱敏由 `substr` 自拼接改为 `replace()`；`CFastVFSUrl` 单参构造标记 `explicit`。
- 已同步更新 `kodi-101.50-builtin-fastvfs.patch`，对干净 Kodi 源码 `git apply --check` 通过。

### 3. 本轮本机验证结果

| 检查项 | 结果 |
|---|---|
| `scripts/lint.sh -v` | PASS（FAIL=0，SKIP=1：aarch64 交叉 ASan 工具链缺失） |
| Python 全家桶（py_compile/pyflakes/flake8/pylint/black/mypy） | 19 个文件全部 PASS |
| Shell（bash -n / shellcheck，lint-scope） | 全部 PASS |
| C（cppcheck / clang-tidy / host ASan+UBSan） | FastVFS 相关 C++ warning/performance/portability 0；clang-tidy 0 用户代码警告；ASan+UBSan 14/14 PASS，0 条 sanitizer 报错 |
| `scripts/smoke-test-dune` | PASS=249，FAIL=0，SKIP=105（均为本机无镜像产物项）；ant XML 校验 PASS；按钮契约 75 项 PASS |
| `scripts/ci-local.sh`（安装 Ant + 使用静态 libcurl 8.6.0） | lint/aipq-bench/skin-audit/fastvfs-harness/smoke/ant 全 PASS；FAIL=0；仅 aarch64 ASan 依赖缺失 SKIP |
| `tools/fastvfs-harness/build_and_run.sh`（静态 libcurl 8.6.0） | PASS=14，FAIL=0 |
| FastVFS harness ASan+UBSan 手工构建运行 | PASS=14，FAIL=0，0 条 AddressSanitizer/UBSan 报错 |
| `cppcheck --enable=warning,performance,portability`（FastCurlFile/FastVFSCompat/harness） | 0 warning（第三方 tinyxml2 警告见下） |
| `clang-tidy`（harness.cpp） | 0 用户代码警告 |
| skin kdk（`scripts/verify-kdk`） | errors=0 warnings=0 |

---

## 二、WB 必须检查/修复项

### P0-1 重新完整构建并验证内置 FastVFS 补丁
本机无 CoreELEC ARM 交叉工具链与 Kodi build 目录，本轮改了 `kodi-101.50-builtin-fastvfs.patch` 中的 C++ 清理项，必须在构建机复验：

1. 从干净 Kodi 源码（`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`）重新应用补丁、clean 全量重编 Kodi 与固件镜像。
2. 构建机运行：
   ```bash
   python3 tools/fastvfs-p2/compile_check.py \
     --build-dir <build.*/build/kodi-*/.armv8a-*> \
     --kodi-src   <对应 kodi 源码目录>
   ```
   要求 4/4 通过（`FastCurlFile.cpp`、`FastVFSCompat.cpp`、`CurlBuffer.cpp`、`tinyxml2.cpp`）。
3. 确认以下清理改动无编译回归：`CFastVFSUrl` 构造 `explicit`、`FastCurlFile` 析构限定调用、脱敏 `replace()`。
4. 核对 `kodi.bin` 含 `CFastCurlFile::IsEligible`、`FastVFS:` 字符串与 `curl_easy_header` 动态符号；镜像 `/usr/share/kodi/config/guisettings.xml` 含 `filecache.buffermode=3`。

验收：327/327 构建通过或等价全量结果、`compile_check` 4/4、补丁应用零 fuzz/malformed。

### P0-2 真机回归（接 `docs/wb-test-fix-R145-fastvfs.md`）
以下仍待真机验证，不能只凭构建成功判定完成：
- 旧 `vfs.stream.fast` 插件未卸载/已禁用两种状态下，内置 FastVFS 均接管 STRM/302/ISO 视频请求，且日志出现 `FastVFS:` 证据。
- Emby STRM→302→ISO 原盘起播/章节 Seek/切集/暂停；MKV/MP4；无 Range 服务器；弱网断流恢复；2 小时以上长播不卡死/OOM。
- `/storage/.kodi/temp/kodi.log` 不得出现 `api_key=`、`Authorization:`/`Cookie:` 值或带账号密码 URL。
- 刷机与 OTA 两条路径下 `filecache.buffermode=3` 生效（旧值 `4`/`1`、缺节点、`.kodi.FAILED`、`.kodi-data.persist` 副本）。

### P1-1 第三方 `StreamFast` / `tinyxml2` 静态分析告警
以下来自上游 `vfs.stream.fast 2.2.0` / `tinyxml2`，本轮未强行改上游语义，需 WB 评估修复或在上游兼容层做最小修正并复测：

`cppcheck --enable=warning,performance,portability` 在第三方文件中的告警：
- `StreamFast/tinyxml2.h`: `uninitMemberVar`（`DynArray::_pool`，3 个模板实例）、`invalidPrintfArgType_sint`（`printf %d` 对 `size_t`，portability）。
- 建议优先评估升级/替换 tinyxml2 或局部修正格式化字符串；不要改动 FastVFS 缓存语义。

`cppcheck --enable=style` 额外项（非阻断，建议确认）：
- `StreamFast/CurlBuffer.cpp`: `Truncate` 可声明 static（inconclusive）、`m_write_paused` 恒真条件、局部 `cl` 遮蔽外层变量、`CacheWriteCallback`/`HandleWrite` 参数可 const、`self` 可 const。
- 其中 `m_write_paused` 恒真条件可能是上游逻辑遗留，请 WB 结合 2.2.0 行为确认后再改，勿破坏写入暂停/恢复。

### P1-2 仓库内第三方 Python / Shell 的既有告警（未纳入自研 lint-scope）
- 全部 313 个 Python 编译已 0 错 0 警告；但全仓 `pyflakes` 仍有约 84 行历史告警（主要在 `packages/addons/service/docker/source/default.py`、`browser/chrome/source/default.py`、`sundtek-mediatv` 等上游 addon，多为 Kodi 注入全局符号/旧代码），本轮未批量改动上游 addon 行为。
- 全仓 `shellcheck` 对未纳入 lint-scope 的上游脚本仍有约 85 条 warning（如 `bootloader/update.sh`、`kodi.sh`、`tools/RPi/*.sh` 等），主要为 LibreELEC 上游 busybox/bash 写法；本轮只修了自研/改动脚本范围。
- `scripts/genbuildplan.py`、`scripts/pkgbuilder.py` 已清掉 `pyflakes` 告警，但属于上游 LibreELEC 构建脚本，未强行 black/pylint/mypy 全量重排；如需纳入严格 Python 全家桶，请 WB 评估是否单独格式化并承担 diff 风险。

### P1-3 环境 / 工具链项
- 本机缺 `aarch64-linux-gnu-gcc`、`qemu-aarch64`，`scripts/asan-aarch64.sh` 为 SKIP；构建机有工具链后请执行 `bash scripts/asan-aarch64.sh`，要求 8 组参数 PASS。
- 构建机 `ant` 需在 `PATH` 或设置 `ANT_BIN`/`ANT_HOME`（本轮本机用外部 Ant 目录设置 `ANT_BIN` 后 ant XML 门禁 PASS）。
- `tools/fastvfs-harness` 依赖 libcurl >= 7.83（`curl_easy_header`）；系统 libcurl 过旧时需按 README 用静态库 8.6.0 指定 `CURL_CFLAGS`/`CURL_LIBS` 运行，不应长期 SKIP。

---

## 三、建议执行顺序与回报

```bash
# 1) 静态门禁
bash scripts/lint.sh -v
bash scripts/smoke-test-dune

# 2) 完整 CI（有 ant / curl>=7.83 时）
CURL_CFLAGS="-I<curl>/include" \
CURL_LIBS="<curl>/lib/libcurl.a -lz" \
ANT_BIN=<ant可执行文件> bash scripts/ci-local.sh

# 3) 构建机
python3 tools/fastvfs-p2/compile_check.py --build-dir <build-dir> --kodi-src <kodi-src>

# 4) 真机刷机后按 docs/wb-test-fix-R145-fastvfs.md 执行 P0-3/P0-4/P1
```

回报要求：
- 每个修复单独 commit，写明 `fix(fastvfs): ...` / `fix(thirdparty): ...`；
- 附构建日志（错误数）、`smoke-test-dune` 汇总、`ci-local` 汇总、`compile_check` 结果、harness 的 `PASS=14 FAIL=0`；
- 真机日志先脱敏（去除 api_key/Cookie/账号密码）再提交；
- 若第三方告警按预期保留不修，请在本文档勾选并注明原因；完成 P0 全部项后再标记本清单关闭。