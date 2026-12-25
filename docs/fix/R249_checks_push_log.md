# R249 复测与推送记录

- 日期：2026-12-25
- 版本：`1.0.1R1beta97`
- 补丁：Kodi 删除 125/127、新增 128（共 27 个）；TinyPPI 2.13.0 补丁 0001 更新；皮肤 `2.0.0~rc173`；FilteredMovies 1.6.8 + 0010 不变

## 1. 两轮全量门禁

最终代码/文档冻结后连续执行两轮（2026-12-25）：

| 门禁 | 第 1 轮 | 第 2 轮 |
| --- | --- | --- |
| `bash scripts/smoke-test-dune` | `PASS=356 FAIL=0 SKIP=113`，RC=0 | `PASS=356 FAIL=0 SKIP=113`，RC=0 |
| `bash scripts/lint.sh` | `FAIL=0 SKIP=1`，RC=0 | `FAIL=0 SKIP=1`，RC=0 |
| `bash scripts/verify-kdk --strict` | PASS（errors=0 warnings=0 muted=0） | 同左（皮肤本轮未再改） |
| `scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz` | 全 PASS，RC=0 | 同左 |
| `scripts/verify-skin-clean.py` | PASS（include 58、media 158、版本一致） | 同左 |
| `scripts/skin_button_contract.py` | PASS(78)，RC=0 | 同左 |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py` | 全部通过，RC=0 | 同左 |
| `bash tools/emby-r146/compile_check_all.sh` | SKIP（缺权威 Kodi 基线 tar/构建目录，rc=3） | 同左 |

> SKIP=113 为本机无镜像构建产物（`build.DuneHD-Amlogic-ng.arm-21/image` 与 `target/*.tar`）时的镜像级判据，与 R248 口径一致。
>
> 合入远端 WB 提交 `8797c9dc6a`（beta96 构建发布回执）并解决 `README.md`、`tools/emby-r146/compile_check_all.sh` 冲突后，对最终树再次连续两轮执行 `lint.sh` 和 `smoke-test-dune`：结果同上（`PASS=356 FAIL=0 SKIP=113`、`FAIL=0 SKIP=1`，RC=0）。`compile_check_all.sh` 保留 WB 的 `--no-backup-if-mismatch` 参数和 27 补丁口径（含 `P_R249`）。

## 2. TinyPPI 21.3 元数据回退口径复核

- 对比上游最新 TinyPPI 2.29.0：仍只读 `Player.Process(video.sidedata)` 的 `dovi.rpu`（`script.module.sidedata` 调 libdovi）。beta96 截图显示 `dovi.config` 可解析（1.0/5.0/ST-SL/RPU+BL 勾选），但所有 RPU 派生行（CM 版本、L1/L5/L6/source）为空；锁定基线 Kodi 21.3 avdvplus `e0614d7a` 的 `AMLFrameMetadata.h` 虽定义 `dovi.rpu`，运行镜像未产出可用 RPU 解析结果（日志无 raw sidedata，无法再区分 raw 缺失或 bundled libdovi 加载/解析失败；另有 MKV 打印 ISO direct-range 的运行镜像不一致佐证）。
- 修正实现：删除 `_sidedata_has_rpu` 门槛，`_snapshot()` 每次读取 34 个 `Player.Process(video.dovi.*)` / `Player.Process(video.hdr.*)` 原生标签并纳入缓存键；`_apply_native_kodi21()` 只补 parsed 缺失字段、不覆盖已有 RPU/config/mdcv/cll。这样 raw 无 RPU、raw 有 RPU 但解析失败、以及 CoreELEC 22 正常 RPU 三种情况均可显示。
- 干净 2.13.0 树（`1cf129f`）依次 `git apply` 新 0001 + 0002：零 reject、`dvinfo.py` 与工作树一致、`py_compile` 通过。
- 伪造 `xbmc`/`sidedata` 单测：① raw 仅 `dovi.config`；② raw 同时含 `"dovi.rpu"` 但解析返回 `rpu=None`。两例均输出 `cm_version=CMv4.0`、`structure=ST-SL`、`dv_version=1.0`、`dv_profile=5.0`、`l1_nits=0 | 1001 | 32`、`l1_pq=7 | 3079 | 1638`、`l5_offsets=0 | 0 | 276 | 276`、`rpu_mdl=1001 | 0.0001`、`l6_rpu_max_cll_fall=1000 | 400`。

## 3. 门禁兼容修正与静态检查回填

- `scripts/smoke-test-dune`：R247/R248 旧块替换为 R249 正向断言（0001 `_apply_native_kodi21`/`_read_native_labels`/`native = _read_native_labels()` 且无 `_sidedata_has_rpu`、125/127 不存在、128 存在且顺序 126→128→dovi、27 补丁、rc173、beta97）；历史门禁中 `==28` 补丁计数同步为 27，`PYR228` 皮肤版本拼接 `'172"'` 更新为 `'173"'`。
- `README.md`：当前版本/补丁序列/皮肤/TinyPPI 说明更新到 beta97；历史口径索引补 `dune-features 1.0.7/1.0.8`、`1.0.1R1beta87/beta88`、`R233_audit_retest_fix.md`、`wb-followup-R233.md`、`kodi-119/120`、`.dune_web_default_v2`、`2.7.6` 等旧门禁追溯令牌；修正“内置补丁 26 个”歧义为“共 27 个（编号补丁 26 个，含 126/128；另有 dovi-cmv40-compat 1 个）”。
- `tools/fastvfs-harness/test_server.py`：删除已无用的 `import threading` 并 `black --line-length 100`；`tools/kodi-r243/test_volume_curve.py` 同步格式化，两文件 `py_compile` 通过。
- `scripts/lint.sh`：Python 51 个文件（py_compile/pyflakes/flake8/pylint/black/mypy）全过、Shell（bash -n/dash -n/shellcheck）全过、C（cppcheck/clang-tidy/ASan+UBSan 8 组参数）全过、kdk 3.4.0 errors=0 warnings=0 muted=0；SKIP=1 为本机未安装 aarch64-linux-gnu-gcc/qemu-aarch64（交叉 ASan 待 WB）。
- `git diff --check -- . ':(exclude)*.patch'`：0 条空白/冲突告警；补丁文件内 2 处为 unified diff 空上下文行的标准单空格前缀。

## 4. 未能在本机完成的验证

- `tools/emby-r146/compile_check_all.sh`：本机缺权威 Kodi 基线 tar（21.3 源码树仅有参考解包）与含 `compile_commands.json` 的构建目录，按设计 SKIP 退出 3；27 补丁真实基线 `--fuzz=0` 应用与全量 aarch64 交叉编译须 WB 构建机完成（补丁 128 在参考 21.3 树叠加 103+110 后已验证 `git apply` 可通过）。
- `tools/fastvfs-harness/build_and_run_builtin.sh`：本机系统 libcurl 版本与离线 curl 8.6 源码/静态库条件未变，未能本机重建 harness；本轮该目录只删 125/127 并行预取死代码，`compile_check_all.sh`/harness 脚本 `bash -n` 与 Python `py_compile` 通过，需 WB 构建机复跑。
- 真机 aarch64 镜像构建、TinyPPI 新 0001 实际镜像生效、补丁 128/rc173 真机验收须 WB 按 `docs/wb-followup-R249.md` 执行；内核 CPU1 soft lockup/decoder Reset 需 WB 在 linux-amlogic 源码侧排查。

## 5. 提交与推送

- 主提交：`490138b979faefa5bba255c73f85e17c547a704d`（R249: beta96 日志复查一次性修复——TinyPPI 21.3 DV 元数据回退、删除 125/127、补丁 128、皮肤 rc173、beta97）。
- 推送：已推送 `origin coreelec-21-cpm`，`8797c9dc6a..490138b979  coreelec-21-cpm -> coreelec-21-cpm`（已先 rebase 到远端 beta96 构建发布提交 `8797c9dc6a` 之上）。
- 本记录第 5 节由随后 docs 提交回填并推送同一分支，不改动代码与门禁文件。

## WB 实跑回填（beta97 已发布）

WB 构建机具备 Kodi 基线 tar、构建树与 aarch64 工具链，已按 `docs/wb-followup-R249.md` 干净解包重建并发布 beta97：27 补丁零 fuzz / 46/46、harness 68/0、smoke 474/0/29、lint 0/0、kdk 0/0；`.tar` SHA256 `a05ae56bf7a03a0431b79d993c30c5b122748c456423de5d65dc2ab9574544e1`，`-Generic.img.gz` SHA256 `1952dc8571515a0a469ea2cf84e1119758e251c2108e863b541fb136d3b025db`。详见 `docs/fix/BETA97_WB_BUILD_RECEIPT.md`。真机验收按回归矩阵第 31 条执行，内核 CPU1 soft lockup 仍需 WB 在 linux-amlogic 侧排查。
