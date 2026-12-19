# R163 下一轮执行文档（后续处理清单）

日期：2026-12-19
适用分支：`coreelec-21-cpm`
当前基线：`4e58dd2636`（R161/R162 修复 + WB 门禁复核回执）
当前发布版本：`1.0.1R1beta66`（已上线）
文档用途：下一轮开始时按本清单逐项执行、取证、复测和提交；未完成项不得标 PASS。

---

## 一、当前状态摘要

### 已完成

- R161 修复：
  - `scripts/check-logging-convention.sh` 未初始化变量导致 `set -u` 下 `unbound variable`；
  - `tools/download-cleaner` 条件判断缺少 `[ ]`；
  - `tools/download-cleaner` 待更新包列表按数组元素追加。
- R162 修复：
  - `packages/addons/service/locale/source/settings-default.xml` 缺失引号；
  - `packages/sysutils/v4l-utils/keymaps/kvim2.toml` 重复 `0x111` 键；
  - `packages/python/devel/meson/package.mk` 重复 `makeinstall_host`，恢复 `make_host`；
  - 5 个上游补丁（tslib / vdr / ffmpeg / media_tree / fbdev）通过 `git apply` 严格格式校验。
- 已补充 `scripts/smoke-test-dune` 的 34f（R161 3 条）与 34g（R162 4 条）回归断言。
- R161/R162 对固件运行时无行为变化，**不需要为这两轮重编或重发 beta66**。

### 当前证据口径

| 项 | 当前结果 | 备注 |
|---|---|---|
| 本地 `lint.sh` | FAIL=0 SKIP=1 | SKIP 为缺 aarch64 ASan 工具链 |
| 本地 `smoke-test-dune` | PASS=272 FAIL=0 SKIP=112 | 本机缺构建树/工具链时的结果 |
| WB 回执记录 | smoke 388/0/30；`compile_check_all` 16/16；Emby 54/54；FastVFS 夹具 36/36 | 需下一轮归档原始日志后复核 |
| `ci-local.sh` | 本机 FAIL=0 SKIP=6 | 未达到 `FAIL=0 SKIP=0`，下一轮必须关闭 |

---

## 二、下一轮目标

1. **关闭 WB 全语言门禁缺口**：在构建机/CI 上实现 `ci-local.sh` 的 `FAIL=0 SKIP=0`，并保存每项原始日志。
2. **核实 WB 回执数据**：对 smoke 388/0/30、`compile_check_all` 16/16、Emby 54/54、FastVFS 36/36 归档原始日志与提交号；与本地 272/0/112 的环境差异写清原因。
3. **完成 P1 待确认项**：kvim2 键值真机确认、`pkgcheck` 11 条误报复核、Gitee 同步（有凭据时）。
4. **只有出现运行时改动才安排全量重编**：R161/R162 本身不触发重编；下一轮若改了 Kodi/驱动/脚本运行时逻辑，再按发布门禁全量编包，不做无意义增量发布。
5. **真机验收闭环**：回收 beta66 真机自检报告与 P0-01~07 结果，未通过项进入 R163 修复列表。

---

## 三、执行步骤（按顺序）

### 阶段 0 · 拉取与基线冻结

```bash
cd /home/user/Doubao/chats/38459604496519170/beta23-src
git status --short
git fetch origin coreelec-21-cpm
git pull --ff-only origin coreelec-21-cpm
git log --oneline -8
```

验收：工作区干净；记录起始提交号；确认 `DUNE_RELEASE_TAG` 当前值（现为 `1.0.1R1beta66`，见 `projects/Amlogic-ce/devices/Amlogic-ng/options`）。

### 阶段 1 · 读取 R161/R162 文档并核对回执

阅读：

- `docs/fix/R161_FULL_SOURCE_AUDIT_RETEST.md`
- `docs/fix/R162_UPSTREAM_ISSUES_FIX.md`
- `docs/audit-R161-R162-wb-gate-20261219.md`

检查：WB 回执每项结论是否有对应原始日志路径、提交号、构建产物 SHA256；缺证据的项在下一轮回执中列为“待补证”，不得沿用口头结论。

### 阶段 2 · 构建机环境补齐与全语言门禁

WB 构建机需具备：

- `aarch64-linux-gnu-gcc`、`qemu-aarch64`、arm64 sysroot；
- `libcurl >= 7.83`（或通过 `CURL_CFLAGS` / `CURL_LIBS` 指向新库）；
- Kodi 基线 tar（`sources/kodi/kodi-e0614*.tar.gz`）和含 `compile_commands.json` 的 `build.*/build/kodi-*` 目录；
- OpenJDK 11 + `ant`，设置有效 `JAVA_HOME`；
- Python 检查工具：`pyflakes`、`flake8`、`pylint`、`black`、`mypy`（Python 3.11.9）；
- `shellcheck`、`cppcheck`、`clang-tidy`、`gcc`、`g++`、`patch`、`git`。

执行命令：

```bash
mkdir -p docs/fix/logs/R163
CI_LOG_DIR="$PWD/docs/fix/logs/R163/ci-local" bash scripts/ci-local.sh | tee docs/fix/logs/R163/ci-local-summary.txt
bash scripts/lint.sh -v > docs/fix/logs/R163/lint.txt 2>&1; echo lint_rc=$?
bash scripts/asan-aarch64.sh > docs/fix/logs/R163/asan-aarch64.txt 2>&1; echo asan_rc=$?
bash tools/fastvfs-harness/build_and_run.sh > docs/fix/logs/R163/fastvfs-harness.txt 2>&1; echo harness_rc=$?
bash tools/fastvfs-harness/build_and_run_builtin.sh > docs/fix/logs/R163/fastvfs-builtin.txt 2>&1; echo builtin_rc=$?
bash tools/emby-r146/run_tests.sh > docs/fix/logs/R163/emby-tests.txt 2>&1; echo emby_rc=$?
bash tools/emby-r146/compile_check_all.sh > docs/fix/logs/R163/compile-check-all.txt 2>&1; echo compile_rc=$?
JAVA_HOME=<JDK11_HOME> ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint > docs/fix/logs/R163/ant.txt 2>&1; echo ant_rc=$?
bash scripts/smoke-test-dune > docs/fix/logs/R163/smoke.txt 2>&1; echo smoke_rc=$?
```

验收口径：

- `ci-local` 汇总行必须为 `FAIL=0 SKIP=0`；
- 所有脚本 rc=0；
- `lint.txt` 不得出现工具缺失 SKIP（`SKIP=0`）；
- `smoke.txt` 中 34f / 34g 全部 PASS，且 `FAIL=0`；
- `compile-check-all.txt` 为 16/16 且无 `.rej/.orig`；
- `emby-tests.txt` 通过、`fastvfs-*` 通过、`ant` 通过；
- 任一项仍 SKIP：记录原因、责任人、补装计划，不得按 PASS 归档。

### 阶段 3 · P1 项处理

1. **kvim2 键值确认（WB-R162-08）**
   - 真机确认 `0x111` 实际按键；
   - 若为 `KEY_TEXT`，修改 `packages/sysutils/v4l-utils/keymaps/kvim2.toml` 对应映射并补 smoke 断言；
   - 若为 `KEY_ESC`，记录真机证据后关闭该项。
2. **`pkgcheck` 11 条误报复核（WB-R162-09）**
   - 运行 `bash tools/pkgcheck`，为 11 条逐条标注误报依据（条件分支同名函数 / 多行 find 正则 / 反引号引用前文变量）；
   - 不在本轮顺手改解析器；如要治理，单独分支/提交，避免与固件修复混合。
3. **仓库同步**
   - 有 Gitee 凭据时，按回执说明补齐落后提交；无凭据则记录阻塞，不反复尝试。

### 阶段 4 · 真机回收与下一轮修复立项

#### R163-DV-L5-01（P0，下一轮必须修复）：DV L5 字幕信号 mode=1 空场掉回 N

> 2026-12-19 状态：已完成源码补丁 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-103-dv-l5-subtitle-signal-mode.patch`、`smoke-test-dune` 34h 回归与同区域排查；本机静态门禁 PASS（构建/ASan 类 SKIP，SKIP 不算 PASS）。待 WB 全量构建与真机 sysfs 轮询验证；详见 `docs/fix/R163_DV_L5_SUBTITLE_SIGNAL_FIX.md`。

- **源码位置**：`avdvplus/xbmc @ e0614d7a6713369bbcfe42152223f1cdaec3dbf1`，`xbmc/cores/VideoPlayer/VideoRenderers/RenderManager.cpp` 的 `CRenderManager::Render`（约 1577、1757-1838 行）。
- **复现条件**：
  - `coreelec.amlogic.dolbyvision.type = 0`（STD-DV / TV-led）；
  - `coreelec.amlogic.dolbyvision.std.source.metadata.level5 = true`；
  - `subtitles.dolbyvision.l5.signal.mode = 1`（When enabled）；
  - 播放带 L5 元数据（如 top=262、bottom=262）的 4K DV 片源，并启用一条 SRT 字幕轨（`subtitleenabled = true`）。
- **现象**：字幕开启期间，`/sys/module/amdolby_vision/parameters/dolby_vision_subtitles` 在台词间隙从 Y 掉回 N，下一句出现又切回 Y，电视端出现黑边/亮度闪烁。
- **已确认根因**：`signalSubtitles` 计算被整体包在 `if (hasOverlay)` 内；`hasOverlay = m_overlays.HasOverlay(guiSource)` 仅在当前帧存在 overlay 时为真，字幕空场帧直接短路到 `aml_dv_set_subtitles(false)`，mode 1 分支形同“仅当前帧有字幕时生效”。当前源码短路条件为 `HasOverlay(guiSource)`，无单独的 `m_presentsource >= 0` 判断。
- **修复原则**：
  - mode 1（When enabled）必须在 `HasOverlay()` 之前独立判定，只要处于有效 DV L5 播放且**字幕轨确实已启用**就应置 true；
  - 不能只看 `m_SubtitleOn` / `GetVideoSettings().m_SubtitleStream` 或单独 `GetSubtitleVisible()`；需使用播放器权威状态，确认当前有选中字幕轨且字幕开启，必要时应通过 `IRenderMsg` 暴露状态查询；
  - mode 2（When visible）保持依赖 `hasOverlay` 与 `GetVisibleSubtitleSpan()`；
  - 核对并遵循“Restrict subtitles to active picture area / 限制字幕在有效画面内”开启时该功能应无效的语义；
  - 确认“有效 DV L5”是否还需要检查 `doviFrameMeta.has_level5_metadata`；
  - 修复后补回归断言/测试记录，并在真机验证 Y 持续稳定、关闭字幕立即回 N。
- **同区域其他必查项**（下一轮一并排查，不能只修单点）：
  - `subsSignalMode` 0/1/2 三态在 DV/非 DV、L5 开关开/关、字幕开/关、切轨、暂停、快进快退、切集、退出播放后的最终 sysfs 状态；
  - `GetVisibleSubtitleSpan()` 的 `m_lastSubtitleVisible` 是否会在无 overlay 帧残留旧值，导致 mode 2 误判；
  - mode 2 中 `s_lastSig` / `s_lastBars` 静态变量跨播放会话的日志状态残留（仅影响日志也要清理）；
  - `aml_dv_set_subtitles()` 静态 `s_lastSubtitles` 去重状态在播放停止/模式切换时是否有漏清；
  - 外部 SRT、内嵌 SRT/PGS、forced 字幕、蓝光/DVD 导航字幕是否有各自状态差异；
  - `restrictToActiveArea`、`pgsMode`、`subtitleAlign` 组合下 mode 1/2 的行为是否与设置说明一致；
  - 普通 OSD、蓝光菜单等非字幕 overlay 是否会导致 mode 2 误置 true。

#### 真机回收与人工验收

- 回收 beta66 真机自检报告（`dune-selftest.sh` v4.9）与 P0-01~07 记录；
- 自动自检不能替代人工播放验收，必须安排真人实际操作播放器测试，重点覆盖：
  1. **本地 NAS 播放**：1080p/4K、HDR/DV、暂停/继续、快进/快退、选集、音轨/字幕切换；
  2. **Emby 播放**：从 Emby 插件浏览、进入详情页、起播、续播、切集、退出后重新进入；
  3. **快操作压力**：连续快速按遥控器、连续开关播放、连续拖动进度条、播放中快速切集/切源，观察是否卡死、无响应或需要拔插电源；
  4. **退出与待机**：播放中退出、播放中待机/关机、重启后再次播放，确认无卡顿、黑屏、音画不同步或系统无响应。
- 人工测试需记录：测试时间、片源类型、操作步骤、播放耗时/卡顿现象、是否复现及复现次数；异常时保留 `dmesg`、Kodi 日志（`kodi.log` / `kodi.old.log`）和自检日志，按“复现步骤 → 日志 → 根因 → 修复 → 回归断言 → 复测”登记；
- 任何源码修复先在独立提交完成，再更新 smoke/lint 回归。

### 阶段 5 · 重编与发布判定

| 条件 | 是否重编 | 是否发布 |
|---|---|---|
| 仅文档 / 测试脚本 / 构建期脚本 / 补丁格式 / 非目标设备配置改动（R161/R162 属于此列） | **否** | **否**，保持 beta66 |
| 发现真实运行时 bug 并修复，或新增/调整功能 | 是，全量干净构建 | 视版本计划，先门禁全绿再发布 |
| 仅要求验证构建链路（meson / locale / 补丁） | 可在 WB 构建机做一次验证性全量构建 | 不推送 OTA，除非同步升版本号与发布说明 |
| 只做增量编译且无运行时包变化 | 无意义 | 不发布 |

结论：**下一轮默认不安排增量编译发布**；只有阶段 4 出现运行时源码改动，才进入全量构建和发布门禁。

### 阶段 6 · 归档、提交与交付

- 新增/更新回执文档（建议 `docs/fix/R163_RETEST_RECEIPT.md`）；
- 归档：提交号、原始日志、构建产物 SHA256、`ci-local` 汇总行、未关闭风险；
- 提交并推送 `coreelec-21-cpm`；
- 向用户简要汇报：通过项、SKIP 项、是否重编、下一步动作。

---

## 四、验收检查清单（DoD）

- [ ] 工作区干净，HEAD 与远端一致，提交号已记录
- [ ] `ci-local.sh` 输出 `FAIL=0 SKIP=0`
- [ ] `lint.sh -v` 输出 `FAIL=0 SKIP=0`
- [ ] aarch64 ASan+UBSan 8 组参数 PASS
- [ ] FastVFS 独立 harness 与 builtin 均编译重跑 PASS
- [ ] Emby 单测 PASS，双补丁干净基线编译 16/16 PASS
- [ ] ant `validate/audit/kdk/lint` PASS
- [ ] `smoke-test-dune` FAIL=0，且 34f/34g 全部 PASS
- [ ] 已完成人工播放测试（NAS/Emby/快操作/待机重启）并提交测试记录与异常日志
- [ ] R163-DV-L5-01 修复完成：mode=1 字幕轨启用期间 sysfs 稳定 Y，关闭字幕/空场逻辑及相关边界测试通过，并完成同区域其他问题排查记录
- [ ] kvim2 键值有真机或明确风险接受记录
- [ ] `pkgcheck` 11 条误报有逐条确认记录
- [ ] WB 回执中的 388/16-16/36/54 等数据已附原始日志或修正
- [ ] 是否重编/发布有明确书面判定
- [ ] 所有变更已提交推送并交付文档

---

## 五、相关文档

- `docs/fix/R161_FULL_SOURCE_AUDIT_RETEST.md`：R161 审计与修复报告
- `docs/fix/R162_UPSTREAM_ISSUES_FIX.md`：R162 修复报告与 WB 待办总表
- `docs/fix/R163_DV_L5_SUBTITLE_SIGNAL_FIX.md`：R163 DV L5 字幕信号 mode=1 修复报告与 WB 验证清单
- `docs/audit-R161-R162-wb-gate-20261219.md`：WB 门禁复核与重编判定回执
- `docs/wb-handoff-consolidated-R159.md`：R145–R159 WB 统一待办交接