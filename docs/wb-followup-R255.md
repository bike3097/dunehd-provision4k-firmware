# R255 WB 交接单：详情页续播条件修正 + DuneRemote v1.5.0 历史播放

- 固件版本：`1.0.1R1beta102`（源码修复，未 WB 构建）
- 皮肤版本：`2.0.0~rc175`
- 构建分支：`coreelec-21-cpm`
- 仓库：`github-dune:bike3097/dunehd-provision4k-firmware.git`
- DuneRemote 发布分支：`duneremote-app`，tag `DuneRemote-v1.5.0`

## 1. 本轮改动（固件）

1. `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG` 由 `1.0.1R1beta101` 改为 `1.0.1R1beta102`。
2. `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVideoInfo.xml`：
   - id=9「继续播放」`<visible>` 由 `Integer.IsGreater(ListItem.PercentPlayed,0)` 改为 `ListItem.IsResumable`，并补充 R255 注释；
   - id=8「播放」保持原生 `Play()` 从头播放、`defaultcontrol=8`，无 onclick；
   - 其他控件与 `Includes.xml` 未改动。
3. 皮肤 `package.mk` / `files/addon.xml` / `files/changelog.txt` 升至 `2.0.0~rc175`；`addon.xml` `<news>` 置顶 rc175 并裁剪最旧 rc163 行保持 ≤1500 字符。
4. 新增 `release-notes-1.0.1R1beta102`；同步 `README.md`、`scripts/smoke-test-dune`（所有版本断言更新 + R255 门禁块）。
5. 文档：`docs/fix/R255_resume_history.md`、`docs/wb-followup-R255.md`、`docs/fix/R255_checks_push_log.md`。

不涉及：Kodi C++ 补丁（仍 30 个）、内核补丁（仍 9 个）、FastVFS、TinyPPI、dune-control（1.0.17）、dune-features（1.0.12）、dune-selftest（v6.4）、其他插件。

## 2. DuneRemote v1.5.0

- 源码与 Release APK 已推送至 `duneremote-app` 分支，tag `DuneRemote-v1.5.0`；APK 位于 `DuneRemote/apk/DuneRemote-v1.5.0.apk`。
- 版本：`versionCode=29`，`versionName=1.5.0`；APK 2,401,996 字节；SHA-256 `6029cfcfd91e0fe6708a97c5894a0e9583de6dc6ecb759ff58559a52a0cbab1e`。
- 签名：APK Signature Scheme v2，证书 SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`（与 v1.4.3 一致，可覆盖安装）。
- 验证：单元测试 102/102 PASS（两轮）、Detekt 0、Lint `No issues found`（两轮）、R8 Release 构建与 `apksigner verify` 通过。

## 3. 需要 WB 执行

1. 干净拉取 `coreelec-21-cpm`，确认 HEAD 为 R255 提交且工作树干净。
2. 按既有流水线构建 `1.0.1R1beta102` 镜像并记录产物 SHA256；构建日志需确认皮肤打包为 `2.0.0~rc175`、`/etc/os-release` 与 `/etc/release-notes` 使用 `beta102`。
3. 在现有 beta101 真机环境刷入 beta102（或 OTA，按 WB 既有流程），执行既有真机自检（dune-selftest v6.4）与 `scripts/smoke-test-dune`。
4. 安装 DuneRemote v1.5.0 覆盖 v1.4.3，检查历史记录与续播；APK 可由 `duneremote-app` 分支 `apk/` 目录取得。

## 4. 真机验收清单

### A. 详情页「继续播放」

| # | 操作 | 预期 |
|---|---|---|
| 1 | 进入一部从未播放过的电影详情页 | 只显示「播放」，不显示「继续播放」 |
| 2 | 播放任意电影 1–2 分钟后停止，返回详情页 | 显示「继续播放」，焦点默认仍在「播放」 |
| 3 | 点击「继续播放」 | 从上次断点附近续播（Kodi 书签位置）；对白/画面与断点衔接，无从头开始 |
| 4 | 详情页点击「播放」 | 从头播放（不是从断点） |
| 5 | 播放至 ≥95% 或让 Kodi 标记看完，返回详情页 | 不显示「继续播放」；播放历史中该片仍保留但无续播点 |
| 6 | 在进度约 0.3%–0.4% 时停止（若可构造），返回详情页 | 仍显示「继续播放」（旧 PercentPlayed 条件会误隐藏） |
| 7 | 剧集分集重复 #1–#5 | 与电影一致；选集页仍可切换集数；收藏/返回/搜索按钮正常 |
| 8 | 遥控器焦点导航 | 默认焦点 id=8；上下左右/返回符合既有行为，无死焦点 |

### B. DuneRemote v1.5.0 历史播放

| # | 操作 | 预期 |
|---|---|---|
| 1 | 覆盖安装 v1.5.0，先播放一部电影并停止 | 「媒体 → 历史播放」出现该片，类型角标「电影」，显示进度条与续播时间 |
| 2 | 播放一集电视剧并停止 | 历史出现分集，类型角标「剧集」，副标题带剧名/季集信息 |
| 3 | 从电视端直接播放一条影视库内容 | App 下一轮轮询后自动出现在历史（来源为 Kodi） |
| 4 | 历史页切换「全部/电影/剧集/其他」 | 列表按类型过滤正确，最近播放在前 |
| 5 | 点击电影历史条目 | Kodi 从断点续播；已看完条目从头播放 |
| 6 | 点击剧集分集历史条目 | 从该分集断点续播 |
| 7 | 点击 Emby 来源历史条目 | 重新解析地址后从断点续播；失败最多重试一次，提示续播定位失败仍从头播 |
| 8 | 历史页点「同步」 | 合并 Kodi 视频库 `lastplayed`，已看过的旧条目可见，本地较新断点不被覆盖 |
| 9 | 杀掉 App 重开/重启盒子 | 历史记录仍在（SharedPreferences 持久化） |
| 10 | 多选/滚动/空态/断开连接 | 空态提示正常，离线时不崩溃，连接恢复后可刷新 |

## 5. 回滚与风险

- 回滚皮肤：把 `DialogVideoInfo.xml` 的 `<visible>` 还原为原条件并回退 `options`/skin 版本；无数据库迁移、无 C++ 行为变更。
- 风险：`ListItem.IsResumable` 依赖 Kodi 21.3 的 `CFileItem::IsResumable()`；已核对 21.3 源码，若 WB 构建树使用了不同基线需确认该 infolabel 仍存在（既有 Kodi 21.3 支持）。
- DuneRemote 历史记录仅保存公开元数据，不含鉴权信息；`SharedPreferences` 随应用数据保存，覆盖安装保留、卸载清除。
- 真机 UI 手工走查未在当前环境执行（无 Android 模拟器/电视设备），需 WB 在真机按上表验收并回传 `kodi.log`、DuneRemote 日志与截图/录屏（如可）。
