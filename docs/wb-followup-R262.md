# WB 交接单 R262 / beta107（dune-selftest v6.8，DuneRemote v1.5.1）

## 需 WB 构建机执行
1. 干净解包源码，确认 `DUNE_RELEASE_TAG="1.0.1R1beta107"`；执行 `bash tools/emby-r146/compile_check_all.sh`，应零 fuzz 应用 32 个 Kodi 补丁（新增第 32 个 `kodi-133-r262-resume-button-visibility.patch`，修改 `xbmc/video/dialogs/GUIDialogVideoInfo.cpp`）。
2. 重新构建 Kodi 21.3 与皮肤 `skin.bluray 2.0.0~rc175`（`DialogVideoInfo.xml` 已移除 id=9 的 ListItem.IsResumable 可见条件）。
3. 打包 `dune-features`（`ess-hw-detect.sh` 更新、`dune-selftest.sh` v6.8）；`dune-control 1.0.17` 无需升版（R261 AC3 修复已在）。
4. 真机测试 DuneRemote：安装 `DuneRemote-v1.5.1.apk`（来自 `duneremote-app` 分支 `DuneRemote/apk/`，versionCode 30 / versionName 1.5.1），覆盖安装保留历史记录。
5. 门禁：`bash scripts/smoke-test-dune`、`bash scripts/lint.sh -v`、`bash tools/emby-r146/compile_check_all.sh`。

## 变更清单
- 补丁 133：`CGUIDialogVideoInfo::Update()` 按 `GetResumePoint().IsPartWay()` 显式 `SET_CONTROL_VISIBLE/CONTROL_ENABLE` 或 `SET_CONTROL_HIDDEN/CONTROL_DISABLE` id=9 续播按钮。
- 皮肤：`DialogVideoInfo.xml` id=9 删除 `<visible>ListItem.IsResumable</visible>`，其余按钮/配色/focus 不变。
- `ess-hw-detect.sh`：`fip_display` 不再用 `/dev/fb1`，只认真实 FIP/VFD 节点或 fb 名；`led_indicator` 识别 `strip-blue/red/green` 与 `*-0045`。
- `dune-selftest v6.8`：新增 R262 续播按钮显隐 + 硬件探测准确性检查。

## 真机验收
| 项 | 操作 | 通过标准 |
|---|---|---|
| 详情页续播按钮 | 播放电影 30 秒后停止，回到 FilteredMovies/Kodi 影视库打开该片详情 | 显示「继续播放」；点击从断点继续；未播放/看完影片只显示「播放」 |
| 历史去重 | 打开 DuneRemote 媒体→历史播放，同步 | 「谍网追凶」只出现一张电影卡；「大闹天宫」只出现一张电影卡（有海报、电影角标） |
| 历史续播 | 点击历史中任意电影/剧集/其他 | 实际从卡片所示时间继续；无「自动跳转失败」误报（除非真正 seek 10 次均失败） |
| 硬件探测 | dune-control → 高级 → 硬件探测 | `ess_dac=not_present`、`fip_display=not_present`、`usb_vfd=not_present`、`led_indicator=present` |
| 自检 | `dune-selftest` | v6.8，FAIL=0，20s 中 R262 两项 PASS |

## 备注
- 续播按钮依赖条目自身 `GetResumePoint().IsPartWay()`：若某影片只在 DuneRemote 本地历史有余量而 Kodi 书签从未保存（例如通过直链播放但从未进入 Kodi 影视库），点击 DuneRemote 历史可按 App 记录补 Seek；Kodi 详情页仍只对它有书签的条目显示续播按钮，这是 Kodi 数据模型边界。
- 代码与门禁记录见 `docs/fix/R262_checks_push_log.md`，产物 SHA256 与推送记录见该文件。
- SHA256 记录：见 R262_checks_push_log.md。
