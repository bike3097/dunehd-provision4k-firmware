# R163 DV L5 字幕信号 mode=1 修复报告

- 日期：2026-12-19
- 分支：`coreelec-21-cpm`
- 修复前基线：`46bc629e1e`（`docs(R163): register DV L5 subtitle signal mode=1 bug for next round`）
- 当前发布标记：`1.0.1R1beta66`（位于 `projects/Amlogic-ce/devices/Amlogic-ng/options`）
- 上游 Kodi pin：`avdvplus/xbmc @ e0614d7a6713369bbcfe42152223f1cdaec3dbf1`
- 新增补丁：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-103-dv-l5-subtitle-signal-mode.patch`
- 回归门禁：`scripts/smoke-test-dune` 新增 `34h` 段

## 一、问题与根因

复现条件：

- `coreelec.amlogic.dolbyvision.type = 0`（STD-DV / TV-led）
- `coreelec.amlogic.dolbyvision.std.source.metadata.level5 = true`
- `subtitles.dolbyvision.l5.signal.mode = 1`（When enabled）
- 4K DV 片源带 L5 元数据（如 `top=262, bottom=262`），开启 SRT 字幕轨

原实现中 `CRenderManager::Render` 的 `signalSubtitles` 整段位于 `if (hasOverlay)` 内；`hasOverlay = m_overlays.HasOverlay(guiSource)` 只表示**当前帧**是否挂有 overlay。台词间隙没有 overlay 时，代码直接短路到 `aml_dv_set_subtitles(false)`，mode=1 分支根本不会执行，因此表现为：

- 有台词帧：`/sys/module/amdolby_vision/parameters/dolby_vision_subtitles = Y`
- 空场帧：掉回 `N`
- 下一句出现：再次切回 `Y`

即 "When enabled (1)" 退化成了 "仅当前帧有字幕绘制时生效"，导致电视端 L5 在原始值与 0 之间反复跳变，出现黑边/亮度闪烁。

## 二、修复内容

### 1. 暴露播放器权威字幕状态

- `xbmc/cores/VideoPlayer/VideoRenderers/RenderManager.h`
  - `IRenderMsg` 新增 `virtual bool IsSubtitleTrackEnabled() const { return false; }`
- `xbmc/cores/VideoPlayer/VideoPlayer.h` / `VideoPlayer.cpp`
  - 新增 `CVideoPlayer::IsSubtitleTrackEnabled() const override`
  - 非 DVD：确认 `m_VideoPlayerVideo` 存在、`m_content.m_subtitleIndex >= 0` 且 `GetSubtitleVisible()` 为 true
  - DVD：由 navigator 的 `GetSubtitleVisible()` 直接给出权威状态（与 `GetSubtitleVisible()` 中的 `IsSubtitleStreamEnabled()` 路径一致）
  - 不只依赖 `m_SubtitleOn` / `VideoSettings.m_SubtitleStream`（自动选集、蓝光菜单、forced 字幕等路径不一定同步），也不单独依赖 `GetSubtitleVisible()`（无字幕轨时也可能为 true）

### 2. 调整 mode 状态判定顺序

- `xbmc/cores/VideoPlayer/VideoRenderers/RenderManager.cpp`
  - 将 `dvSourceLevel5` / `subsSignalMode` 计算移到 `if (hasOverlay)` 之外
  - `subsSignalMode == 1`（When enabled）：只依赖有效 DV L5 + 字幕轨确实启用 + 未启用“限制字幕在有效画面内”的 restrict 条件，不再依赖当前帧 `hasOverlay`
  - `subsSignalMode == 2`（When visible）：保持原有逻辑，仍要求 `hasOverlay`，并使用 `GetVisibleSubtitleSpan()` 的 span 与 L5 偏移判定
  - 最后统一调用 `aml_dv_set_subtitles(signalSubtitles)`
- `CRenderManager::UnInit()`
  - 增加 `aml_dv_set_subtitles(false)`，避免退出播放后残留 `Y`

### 3. 补丁应用顺序

`scripts/unpack` 按项目补丁目录 shell 通配顺序应用；新补丁位于：

1. `kodi-101.50-builtin-fastvfs.patch`
2. `kodi-102-native-emby.patch`
3. `kodi-103-dv-l5-subtitle-signal-mode.patch`（新增）
4. `kodi-dovi-cmv40-compat.patch`

新补丁只修改 `RenderManager.cpp/.h`、`VideoPlayer.cpp/.h`，现有 101/102 补丁不涉及这些文件，预计无冲突；已在干净基线副本上用 `patch -p1 --fuzz=0 --batch` 验证通过。

## 三、同区域排查结论

| 检查项 | 结论 | 处理 |
|---|---|---|
| mode 0/1/2 在 DV/非 DV、L5 开关、字幕开关、切轨、暂停、退出播放下的状态 | mode 0/非 DV/L5 关：`subsSignalMode = 0`，输出 false；mode 1：改为独立判定；mode 2：保留原语义；`SetSubtitleVisible(false)` / `SetSubtitleVisibleInternal(false)` 已有立即置 false；`UnInit` 新增 false 清理 | 已修复/已验证静态路径 |
| `GetVisibleSubtitleSpan()` 的 `m_lastSubtitleVisible` 无 overlay 帧残留 | mode 2 仅在 `hasOverlay` 为 true 时读取；`hasOverlay` true 时本帧已先执行 `m_overlays.Render(guiSource)` 更新 span；`hasOverlay` false 时 mode 2 不会读取旧值 | 无功能问题，不改逻辑 |
| mode 2 的 `s_lastSig` / `s_lastBars` 静态变量跨会话残留 | 仅影响 DEBUG 日志去重，首个相同状态可能少打一行日志 | 记录为日志级遗留，不影响播放行为 |
| `aml_dv_set_subtitles()` 静态 `s_lastSubtitles` 去重状态 | mode 0/关闭字幕/退出播放均落到 false；`UnInit` 补清理，避免会话结束残留 Y；重启进程静态状态归零 | 已补清理并静态核对 |
| 外部 SRT / 内嵌 SRT / PGS / forced / DVD / 蓝光字幕 | SRT/PGS/forced 通过 `m_content.m_subtitleIndex`（`UpdateContentState` 在 `OpenStream` 后更新）+ `GetSubtitleVisible()` 判断；DVD 单独走 navigator 权威状态；蓝光 demux 字幕沿同一路径 | 需要在真机补测 forced/PGS/蓝光路径 |
| `restrictToActiveArea`、`pgsMode`、`subtitleAlign` 组合 | mode 1 使用 `restrictAppliesToText || restrictAppliesToImage` 作为关闭条件；mode 2 保持原 `restrictAppliesToText` 门控。当前上游两变量计算式相同（`restrictSubsOn && pgsMode == 0 && align == ORIGINAL`） | 保留上游定义，未扩大改动范围 |
| 非字幕 overlay（OSD、蓝光菜单）误触发 mode 2 | `GetVisibleSubtitleSpan()` 在 `CRenderer::Render` 中仅对 subtitle overlay 累加 span，无字幕 overlay 时 `m_lastSubtitleVisible = false` | 无功能问题 |
| `hasOverlay` 提前条件 / `m_presentsource >= 0` | 原源码短路条件只有 `HasOverlay(guiSource)`，没有单独的 `m_presentsource >= 0` 检查；本次修复只拆开 mode 1 对 `hasOverlay` 的依赖 | 与用户定位一致 |

补充说明：没有把 mode 1 额外限制为 `doviFrameMeta.has_level5_metadata == true`。该元数据只在 `hasOverlay || m_renderDebug` 时才被惰性读取；mode 1 的语义是"字幕轨启用即保持信号"，且无 L5 元数据时驱动端不会产生 L5 偏置风险。保持原 `dvSourceLevel5` 判定可避免空场帧为了查元数据而额外触发读取。

## 四、复测结果（本机）

| 项目 | 结果 | 说明 |
|---|---|---|
| 补丁 `git apply --numstat` | PASS | 4 个文件统计正常：`VideoPlayer.cpp/.h`、`RenderManager.cpp/.h` |
| 干净基线 `patch -p1 --fuzz=0 --batch` | PASS | 在 `e0614d7a...` 原始 4 文件副本上应用成功 |
| `git diff --check` | PASS | 无空白错误 |
| `bash -n scripts/smoke-test-dune` | PASS | 脚本语法正常 |
| `bash scripts/lint.sh` | PASS（FAIL=0 SKIP=1） | 缺 `aarch64-linux-gnu-gcc`，aarch64 ASan 项 SKIP；kdk 0 error 0 warning |
| `bash scripts/smoke-test-dune` | PASS（PASS=274 FAIL=0 SKIP=112） | 新增 `34h`：补丁结构断言 PASS + `git apply` 严格格式校验 PASS |
| `bash scripts/ci-local.sh` | FAIL=0 SKIP=6 | PASS: lint / aipq-bench / skin-audit / smoke；SKIP: asan-aarch64、fastvfs-harness、fastvfs-builtin、emby-r146-tests、compile-check-all、ant（本机缺工具链 / 构建树） |

**SKIP 不等于 PASS**：本机没有 Kodi 构建树、aarch64 交叉工具链、ant/JAVA_HOME，因此无法在本机验证 `kodi.bin` 实际编译和真机 sysfs 行为。以下项目必须由 WB 构建机 / 真机完成。

## 五、WB 后续动作（必须）

1. **干净全量构建**：在构建机重新解包并应用全部 Kodi 补丁（确认 `kodi-103` 在 `kodi-101/102` 后、`kodi-dovi` 前应用），完成全量构建；确认 `CVideoPlayer::IsSubtitleTrackEnabled()`、`CRenderManager::Render` mode 1 分支编译通过。
2. **真机验证**（按复现条件）：
   - STD-DV TV-led (`type=0`) + `coreelec.amlogic.dolbyvision.std.source.metadata.level5=true` + `subtitles.dolbyvision.l5.signal.mode=1`
   - 播放带 L5（top=262/bottom=262）的 4K DV + SRT 外挂/内嵌字幕
   - 连续轮询 `/sys/module/amdolby_vision/parameters/dolby_vision_subtitles`：两句台词之间空场应持续 `Y`，不应掉 `N`；关闭字幕应立即 `N`；重新启用应在下一帧恢复 `Y`；停止播放/退出后应为 `N`。
   - 回归：mode 0 始终 `N`；mode 2 仅在字幕可见时 `Y`；非 DV 片源 `N`；开启 Restrict subtitles to active picture area 时 mode 1 按文档无效；补测 PGS、forced、蓝光/DVD 字幕、切轨、暂停、快进快退、连续切集。
3. **发布判定**：本补丁修改运行时 C++ 源码，属于真实运行时改动，按 R163 阶段 5 需要全量干净构建并更新版本/发布说明；不能只做增量编译或直接沿用 beta66。构建完成后按既有流程提交新 tag 与固件/OTA 包，并在发布说明中记录本问题与验证结果。
4. **可选增强**：如希望构建机单测覆盖新补丁，可把 `kodi-103` 纳入 `tools/emby-r146/compile_check_all.sh` 的补丁列表，同时同步更新其 smoke 断言与文档口径；当前为避免破坏既有 `compile_check_all` 的 16/16 契约，未改该脚本，由全量构建覆盖。
5. **回归记录**：将上述命令输出、构建产物 SHA256、真机轮询日志和 `dmesg`/`kodi.log` 归档到 R163 回执文档。

## 六、相关文件

- `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-103-dv-l5-subtitle-signal-mode.patch`
- `scripts/smoke-test-dune`（`34h` 段）
- `docs/R163_NEXT_ROUND_EXECUTION.md`
- `docs/fix/R161_FULL_SOURCE_AUDIT_RETEST.md`
- `docs/fix/R162_UPSTREAM_ISSUES_FIX.md`