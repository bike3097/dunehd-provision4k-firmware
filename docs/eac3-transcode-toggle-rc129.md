# EAC3 / AC3 转码独立开关方案与验证报告（R77 / rc129）

## 1. 目标与范围

用户确认本轮只实现此前评估为可移植的 **Dune `eac3_convert` / Kodi AC3 转码独立开关**，不做锐化内核补丁、VFD/TM1628、Dune LED、OSD 参考或 PPPoE。

| 项目 | 结论 |
| --- | --- |
| Dune 固件线索 | `ro.dunehd.eac3_convert=1`（腾讯极光 4 Pro 无此属性） |
| 落地方式 | 使用 Kodi 原生音频设置 `audiooutput.ac3transcode`（Enable Dolby Digital (AC3) transcoding） |
| 是否改内核 | 否；纯 Kodi 配置/UI 层能力 |
| 是否改官方皮肤 | 否；通过 `script.dune-control` 原生对话框操作 |
| 与 `audio-hotplug.py` 关系 | 后者只写 `passthrough`/设备/声道等设置，不写 `ac3transcode`，不会覆盖用户选择 |

说明：Kodi 的 `audiooutput.ac3transcode` 会把无法直通的多声道音频（如 EAC3/DTS 解码后的 PCM）实时编码为 AC3 输出，适合只支持 AC3 的电视/功放；它不是 EAC3 源码透传开关，也不替代 `audiooutput.eac3passthrough`。本开关只负责读写用户设置，不伪造“已生效”状态：成功判据为 JSON-RPC 返回无 `error` 且 `result` 非空。

## 2. 实现设计

- 在 `packages/addons/script/dune-control/default.py` 中新增 `AUDIO_SETTING_AC3_TRANSCODE = "audiooutput.ac3transcode"`。
- 顶层菜单新增「音频 / Audio」（字符串 `30104`），音频菜单提供「AC3 转码（多声道/EAC3/DTS→AC3）」（`30510`）。
- 进入菜单项后通过 `Settings.GetSettingValue` 读取当前布尔值，以「开启 / 关闭」（`30511` / `30512`）列表显示当前状态并用 `（当前）` 标记。
- 选择变化时调用 `Settings.SetSettingValue` 写入布尔值；仅当返回字典不含 `error` 且 `result is not None` 才提示成功（`30513`），否则提示失败（`30004`）。未变化或取消时不做无意义写入。
- 读取失败、返回缺失 `result` 或 RPC 异常时提示失败并记录日志，不崩溃、不假装成功。
- 中英 `strings.po` 同步新增 `30104`、`30510`–`30513`，保持 `msgctxt` 集合一致且中文 `msgstr` 非空。
- 更新 `addon.xml` 描述提及音频转码；沿用既有版本号策略，不主动提升 `dune-control` 版本。

## 3. 测试与回归

- `scripts/smoke-test-dune` 第 6 节增加：`audiooutput.ac3transcode` 常量与 RPC 调用存在性、双语字符串与 `L(id)` 定义检查、以及注入 mock `xbmc/xbmcgui/xbmcaddon` 的 Python 运行时测试（验证读取、写入目标值、成功/失败判据、取消不写入）。
- 第 26 节保留既有 super/dune-control 断言。
- 全量回归（两次）：
  - `bash scripts/lint.sh`
  - `ant validate audit kdk lint`
  - `bash scripts/verify-kdk`
  - `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray`
  - `shellcheck -s busybox -S style -f gcc`（dune-features 全部 `.sh`）
  - `python3 -m compileall` / `python3 -m pyflakes`
  - `bash scripts/smoke-test-dune`
- 完成后 `git push` 到 `coreelec-21-cpm`。

## 4. 执行清单

- [x] 编写本方案文档
- [x] `default.py` 增加音频菜单与 AC3 转码开关（严格 RPC 成功判据）
- [x] 中英 `strings.po` 增加对应字符串
- [x] `addon.xml` / 说明同步
- [x] `scripts/smoke-test-dune` 增加静态与 mock 运行时测试
- [x] 执行全家桶检测与冒烟测试（第一轮）
- [x] 修复发现的问题并二次复测
- [x] 提交并推送 `coreelec-21-cpm`
- [x] 更新本文档检查项与验证结果

## 5. 验证结果（2026-12-16）

第一轮全家桶执行发现 `default.py` 有一处 black 行宽格式不合规，已修正；随后完成两轮完整复测，全部通过：

| 检查项 | 结果 |
| --- | --- |
| `bash scripts/lint.sh` | `FAIL=0 SKIP=0`（Python compile/pyflakes/flake8/pylint/black/mypy、Shell、C cppcheck/clang-tidy/ASan+UBSan、kdk 全通过） |
| `ant validate audit kdk lint` | `BUILD SUCCESSFUL`（内层 lint `FAIL=0 SKIP=1`，为此前既有的 1 项跳过） |
| `bash scripts/verify-kdk` | `errors=0 warnings=0 muted=517`，PASS |
| `skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 8 项检查全部通过 |
| dune-features `shellcheck -s busybox -S style -f gcc` | 0 告警 |
| `compileall` + `pyflakes`（lint-scope 全部 Python） | 通过 |
| `bash scripts/smoke-test-dune` | `PASS=189 FAIL=0 SKIP=104`（新增 R77 4 项全部 PASS；SKIP 为无构建产物/无固件镜像的既有镜像级判据） |

真机使用说明：进入「插件/程序 → DuneHD Enhancements → 音频 → AC3 转码（多声道/EAC3/DTS→AC3）」，选择「开启」后通过 Kodi JSON-RPC 立即生效并持久化；适合只支持 AC3 的电视/功放。该开关不会修改 `audiooutput.ac3passthrough` / `eac3passthrough` 等透传策略（由 `audio-hotplug.py` 按 HDMI 能力管理）。
