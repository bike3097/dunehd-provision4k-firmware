# R293：全量代码审计（vsurround C/脚本收口、lint 覆盖与 compile_check 补洞）

- 日期：2027-01-01
- 基线：`7a5b7bef82`（`1.0.1R1beta126`，已 WB 增量构建发布）
- 分支：`coreelec-21-cpm`
- 范围：自研 Python/Shell/C/XML/皮肤/门禁脚本与 Kodi 内置编译检查脚本；第三方上游不动。
- 目标：审计修复源码，随下一版 WB 构建纳入；不改变 R292 IPTV 设置修复与现有 Kodi 补丁行为。

## 一、审计发现

1. **ALSA `vsurround` 新 C 代码未纳入静态检查全家桶**
   - `scripts/lint-scope.txt` 的 `c:` 只有 `wait-time-sync.c`，`pcm_vsurround.c` / `vsurround_core.c` 及 4 个 host 测试从未经过 lint 的 `cppcheck` / `clang-tidy`。
   - 直接运行 `cppcheck --enable=all` 与 `clang-tidy` 命中：`memset`/`memcpy`/`snprintf` 的未检查 API 检查、`calloc`/`malloc` 的 `sizeof(int)` 与目标结构体类型不匹配、`query_chmaps` 失败路径潜在泄漏、`constVariablePointer`/`constParameterCallback`、测试中 `unsigned char *` 强转 `float *`。
   - `vsurround_core.c` 的 `vsurround_reset()` 全仓库无调用，属于死代码。
2. **`vsurround-ctl.sh` 存在重复实现**
   - `ensure_conf` 与 `reset` 各自内嵌一遍默认配置；`current_enable` 重复实现 `config_get` 的解析；`migrate_legacy_preset` 与 `current_preset` 各自复制一份数值容差比较 awk；`on`/`off` 与 `set enable=` 各自复制一份启用/停用流程。
3. **`compile_check_all.sh` 漏检 R291 两个 Kodi 补丁**
   - R291 的 `kodi-137-r291-bluray-refresh-title.patch`、`kodi-138-r291-stereo-gui-thread.patch` 虽被应用，但 `compile_check.py` 的 `--patch` 列表未传入，改到的 `DVDInputStreamBluray.cpp`、`StereoscopicsManager.cpp` 未纳入该脚本的逐文件交叉编译检查；文件头计数文案仍写「三十五补丁全量编译检查」。
4. **死代码/参数告警**
   - `tools/filteredmovies-r198/test_filter_window.py`、`tools/filteredmovies-r199/test_r199.py` 的 mock lambda 参数 `ms`/`wid` 触发 vulture 100% 未使用变量告警（改为 `_ms`/`_wid`）。

## 二、本轮修改

1. **`pcm_vsurround.c` / `vsurround_core.c` / `.h`**
   - 删除未使用的 `vsurround_reset()` 声明与实现；`vsurround_init()` 改用 C11 聚合零初始化。
   - `query_chmaps`/`get_chmap` 改用 `sizeof(*p)`/`sizeof(*map)` 的准确分配；分配失败显式释放已分配条目再释放数组；`memcpy` 改为逐项赋值。
   - 新增 `copy_config_path()` 做边界检查并拒绝超长配置路径（不再静默截断），移除 `snprintf`；读取路径加 `const`。
   - ALSA callback ABI 必须保留非 const 形参，仅对 `constParameterCallback` 做带说明的 `cppcheck-suppress`，lint 启用 `--inline-suppr`。
   - `test_plugin_load.c` 缓冲区改为 `void *`，消除跨类型指针强转告警。
2. **`vsurround-ctl.sh` 去重收口**
   - 新增 `VSURROUND_SAMPLE` 测试/部署覆盖入口与 `write_default_conf()`（从 `preset_values standard` 派生默认值），`ensure_conf`/`reset` 共用；`current_enable` 复用 `config_get`。
   - 新增 `params_equal()` 统一数值容差比较，旧预设迁移与当前预设查询共用。
   - 新增 `enable_vsurround()` / `disable_vsurround()`，`on`/`off` 与 `set enable=` 共用；保持所有既有提示文案与状态语义。
3. **门禁补强**
   - `lint-scope.txt` 新增 `c-plugin:` 段（插件 2 个源文件 + 4 个 host 测试）；`lint.sh` 对 `c-plugin` 运行 `cppcheck`、`clang-tidy` 与 `run_host_tests.sh`。
   - `run_host_tests.sh` 插件、加载测试与效果测试全部加 `-fsanitize=address,undefined`，ALSA loader/effect 进程设置 `ASAN_OPTIONS=detect_leaks=0`（避免 libasound 进程级缓存误报），并新增 `VSURROUND_SAMPLE` 样本复制回归。
   - `compile_check_all.sh` 补齐 `--patch "$P_R291_A" --patch "$P_R291_B"`，计数文案改为「三十八补丁全量编译检查」；同步更新 `smoke-test-dune` 与 `test_volume_curve.py` 的对应断言。
4. **死代码清理**：filteredmovies 两个测试 mock lambda 参数改为 `_ms`/`_wid`，vulture 100% 置信度复扫为零告警。

## 三、验证结果

- `bash scripts/lint.sh -v`：**FAIL=0 SKIP=0**（Python py_compile/pyflakes/flake8/pylint/black/mypy；Shell bash/dash/shellcheck；C cppcheck/clang-tidy/ASan+UBSan 参数矩阵 + aarch64 qemu ASan；vsurround cppcheck/clang-tidy/ASan+UBSan host tests；kdk 3.4.0 errors=0 warnings=0）。
- `python3 -m vulture --min-confidence 100`（lint-scope Python 全量）：0 告警。
- `bash scripts/smoke-test-dune`：见 `docs/fix/R293_checks_push_log.md` 的最终计数（含新增 R293 门禁）。
- `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`：core/plugin/load/effect/control 全 PASS（插件与效果测试均在 ASan+UBSan 下通过）。
- Kodi 补丁未改动：R292 及之前 38 个补丁内容、顺序不变；本机无 Kodi 权威源码 tar/build 树，`compile_check_all.sh` 仍按设计返回 SKIP(3)，需 WB 构建机重跑以实际覆盖 R291 两文件。

## 四、边界说明

- 设备运行时契约路径（`/storage`、`/usr/lib/alsa`、`/usr/config` 等）按 R264 原则保留绝对路径，不属于硬编码清理对象；本轮新增/修改代码无构建机绝对路径、无重复默认值写入/数值比较/启停流程。
- 不修改 `options` 版本号与 `beta126` 发布说明（beta126 已由 WB 发布）；R293 为源码审计提交，WB 下一版构建时拉取即可，需重编 `alsa-plugins-vsurround` 与 `dune-features`，Kodi 二进制补丁无变更。
