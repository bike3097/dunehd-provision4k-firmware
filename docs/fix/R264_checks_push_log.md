# R264 / beta109 门禁与推送记录

- 日期：2026-12-27
- 版本：`1.0.1R1beta109`（分支 `coreelec-21-cpm`，源码整理，未 WB 构建）
- 基线：`1a6bfbd114`（R263 / beta108 回填后）
- 修复提交：`5f8498fc4c`（`fix(r264): 清理死代码与绝对路径并完成 beta109 门禁`）

## 一、门禁结果（连续两轮）

环境说明：本机缺系统 PATH 中的 aarch64 交叉工具链、Ant 与 dtc；审计时通过临时目录 `r263-tools` 包装调用 `~/.local/crossroot` 内的 aarch64 gcc/qemu（`AARCH64_SYSROOT=~/.local/crossroot`），通过 `~/.build/dtc` 提供 dtc；不改仓库脚本默认行为。

| 检查 | 第 1 轮 | 第 2 轮 | 说明 |
|---|---|---|---|
| `scripts/lint.sh -v` | **FAIL=0 SKIP=0** | **FAIL=0 SKIP=0** | Python 52、Shell 65、C 1；py_compile/pyflakes/flake8/pylint/black/mypy、bash -n/dash -n/shellcheck -S warning、cppcheck/clang-tidy、host + aarch64 ASan+UBSan 各 8 组、kdk 3.4.0 strict errors=0 warnings=0 muted=0 |
| `scripts/audit-extra-scope.sh` | **FAIL=0 SKIP=1** | **FAIL=0 SKIP=1** | FilteredMovies 10 补丁源码 / 自研 ruff F,E9 / 88 XML 良构 / DTB / aarch64 ASan 全 PASS；SKIP=Ant 未安装（本机无 ant 可执行文件） |
| `scripts/smoke-test-dune` | **PASS=368 FAIL=0 SKIP=113** | **PASS=368 FAIL=0 SKIP=113** | SKIP=未检测到 WB 镜像/target 构建产物的镜像级判据；R263 历史块与新增 R264 块 PASS |
| `scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz` | **PASS** | — | 10 补丁应用 + 15 Python + 8 XML + 全家桶/单测全通过；临时审计日志改在 mktemp 目录内 |
| Python 单测（独立执行） | **PASS** | — | `tools/dune-control-r207/test_p1.py` 15 tests OK；`tools/dune-control-r208/test_p2.py` 11 tests OK |
| 死代码扫描 | **0** | — | vulture 2.16 `--min-confidence 100` 对 dune-control、dune-features/scripts、scripts/strm-probe.py、emby4 无告警；pyflakes/pylint/mypy 无未使用告警 |
| 绝对路径扫描 | **0** | — | README、docs、历史发布说明无构建机主目录/工作区/root 主目录绝对路径；`special://home/addons` URI 保留；设备运行时 `/storage`/`/sys`/`/proc`/`/dev`/`/usr`/`/etc` 契约保留 |
| 仓库清洁 | **PASS** | — | 清理 `.mypy_cache`、`.ruff_cache` 与全部 `__pycache__`；无 `.orig/.rej/.bak` 残留；`.gitignore` 新增两项缓存忽略 |

## 二、关键文件 SHA256

```text
3ec9e4c01b24c1a55fe0a54f895597540801ed425de57d5df16d3338edcba185  packages/addons/script/dune-control/state_store.py
1396ba8c043d33592494b6a8edeb1e6a956e88b5197971e66bc5e95aaa26fe43  packages/addons/script/dune-control/emby_writeback.py
154ea63b9346f540f8db453c581c2fc56f72f025c187ddc70d7af6744dea4741  packages/addons/script/dune-control/default.py
2e0d73d911812d8c84cf2db3153309cafd2c30bf0fe944739ccb00a892282c75  scripts/strm-probe.py
4a1337222674d8a5270b2b77f68a1139c98c4500922a630da9bc76e1f0ba7aca  scripts/verify-addon-filteredmovies
b50e039a9f2c584302d3ceea826614b66eaa424ce5a80620757800b44d1b1623  scripts/smoke-test-dune
039bbaa64cb12de50464037d8bb3713a351ec4dafae114838cab9f2a0bf3e390  .gitignore
6717032387ffa6a3b50b469d266ef0335a0e9c818ad3d7560df29bdd4e0736c8  projects/Amlogic-ce/devices/Amlogic-ng/options
fa481afd305252ae54f481f8ea21120e592658e93309c57b4a596002b4e8f584  projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta109
175d0c0d3f10166532b26c6bd38dfe8fda17ec9a04cc0d3dbe1c8f99c2c8f0b3  docs/fix/R264_cleanup_audit.md
ba6b6e42e74b135d4eb44d10aac50797c8ab5460b0e53f2c65acc86517ed831b  docs/wb-followup-R264.md
```

## 三、推送与后续

- 固件仓库：`coreelec-21-cpm` 修复提交 `5f8498fc4c`（R264 / beta109），随后回填本记录并推送 `origin`。
- 当前已发布镜像仍为 beta107（WB 构建）；beta108（R263）与 beta109（R264）待 WB 合并构建并真机回归，按 `docs/wb-followup-R264.md` 执行并回填回执。
- 本机无 Ant，Ant `validate audit kdk lint` 由 WB 构建机执行；官方 `compile_check_all.sh` 在 WB 完整构建树复核 32 补丁、47/47。
