# R225 全量门禁补漏、硬编码清理与冗余文档清理

日期：2026-12-23
目标版本：`1.0.1R1beta82`（随 beta82 构建，不新增单独版本）
范围：全量 cppcheck / clang-tidy / host ASan+UBSan / aarch64 ASan，Ant + Python XML + Python(ruff/pyflakes/flake8/pylint/black/mypy) + Shell(bash/dash/shellcheck)，`verify-kdk --strict`，`smoke-test-dune`，以及自研源码硬编码/死代码/文档冗余审计。

## 一、基线发现与修复

| 项 | 发现 | 处理 |
|---|---|---|
| DTB 一致性门禁 | `audit-extra-scope.sh` 用固定字符串匹配 `dtc` 反编译输出；当前 dtc 1.4.5 输出 `clock-names = "clk_uart", "clk_gate"` 与 `<0x0>`，旧断言 `"clk_uart\0clk_gate"` / `<0x00>` 恒失败，造成 R219 属性缺失假报。实际 `dtb.img` 与单板 DTB 的 SHA256 一致且属性齐全。 | 改为语义正则匹配，兼容 `", "` 与 `\0` 两种字符串输出、`<0x0>`/`<0x00>` 与多行缩进；门禁实际 PASS。 |
| lint-scope 覆盖缺口 | R224 新增的 `legacy-addons-stale-cleanup`、R224 修改的 `kodi-config` 未纳入 `lint-scope.txt`；`pastekodi` 未纳入。 | 三者补入 shell 范围；对三者执行 shellcheck / bash -n / dash -n 均通过。 |
| `pastekodi` 选项分支 | `?) usage "${OPTARG}";;` 写在 `h) usage;;` 前，ShellCheck SC2221/SC2222 报 `?` 通配抢先匹配 `h`，导致 `-h` 走未知参数分支（退出码 1）。 | 调整 `h)` 到 `?)` 前，shellcheck 恢复 0 警告；行为回归为 `-h` 打印 usage。 |
| 冒烟脚本版本硬编码 | `smoke-test-dune` 仍散落当前版本的 `1.0.1R1beta82` / `2.0.0~rc167` / `1.0.15` 共 50 余处，版本升级需批量替换，违背版本单点约定。 | 顶部从 `addon.xml` 读取 `DC_VER` / `SKIN_VER`、从 `options` 读取 `REL` 并导出，全部当前版本断言、mock 与临时夹具改用变量；历史 beta73/beta74/rc166 断言保持当时事实；新增 R225 门禁断言当前版本字面量不再出现。 |
| 文档冗余 | `docs/fix/logs/` 归档大体积历史原始构建日志（约 9.5MB）、`docs/site/` 旧站点快照（约 196KB）、`Plan/` 失效计划，以及 4 份重复/过期规划稿（`plan-*`）。 | 物理删除并更新 README 文档导航；历史版本事实仍在 git 历史、构建回执和各轮 `docs/fix/R*.md` 中可追溯。未删除当前有效报告、WB 交接单和语言/发布文档。 |

## 二、全量检查结果

- C：`cppcheck --enable=all` 0 警告；`clang-tidy` 0 警告；host ASan+UBSan 8 组参数全过；aarch64 交叉 ASan（`AARCH64_SYSROOT=/home/user/.local/crossroot`）PASS。
- Python：46 个文件 py_compile / pyflakes / flake8 / pylint / black / mypy 全过；`audit-extra-scope.sh` 的 Python Ruff `FE9` PASS。
- Shell：范围内全部脚本 `bash -n` / `dash -n` / `shellcheck` PASS（含新增的 3 个）。
- XML / Ant：自研 XML 良构检查 PASS；Ant `validate audit kdk lint` PASS。
- 皮肤：`verify-kdk --strict` 0 errors 0 warnings；`skin_audit.py`、`verify-skin-clean.py`、`skin_button_contract.py` 全过。
- 冒烟：`smoke-test-dune` 开发机 `PASS=331 FAIL=0 SKIP=113`（SKIP 仍为无镜像时镜像级判据）。
- 本地 CI：`ci-local.sh` `FAIL=0 SKIP=5`（PASS：lint/aipq-bench/skin-audit/asan-aarch64/smoke/ant；SKIP：fastvfs-harness、fastvfs-builtin、emby-r146-tests、compile-check-all、compile-check-dvl5，均为依赖缺失）；`audit-extra-scope.sh` `FAIL=0 SKIP=1`（filteredmovies-source，上游 tar 缺失且无法联网）。
- C++ harness：额外对 `tools/fastvfs-harness` / `tools/emby-r146` 源码执行 cppcheck（`warning,style,performance,portability`），仅出现第三方 `tinyxml2.h` 的 `uninitMemberVar/noExplicitConstructor` 与既有 `Truncate` 可静态化提示，无自研运行时缺陷；该目录不纳入 C 门禁的零告警口径，运行测试因本机 libcurl 7.81 记为环境 SKIP 移交 WB。
- 硬编码：生产脚本的版本/发布说明路径已收口到唯一来源；未发现个人绝对路径、明文口令/令牌或环境 IP 硬编码（测试夹具中的临时目录/历史样例除外）。

## 三、未在开发机闭环（移交 WB / 真机）

1. `filteredmovies-source` 校验因本机缺少上游源码 tar 为 SKIP；WB 构建机带 `sources/kodi-addon-filteredmovies/` 缓存时须 PASS。
2. FastVFS harness 两套运行（内置/独立）需 WB 的 libcurl >= 7.83；本机未执行 ASan C++ harness。
3. `compile_check_all.sh` / `compile_check_dvl5.sh` 因缺 Kodi 基线 tar 与构建目录为 SKIP；完整 Kodi C++ 编译由 WB 在 beta82 构建中完成。
4. beta82 镜像构建与真机回归（ISO/MKV 播放、VFS 单层缓存、首次点击插件、旧插件残留清理、DTB 日志降噪）见 `docs/wb-followup-R225.md`。
