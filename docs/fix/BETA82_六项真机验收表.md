# Dune HD Pro Vision 4K / 腾讯极光 4Pro · beta82 六项真机验收表

> 适用版本：`1.0.1R1beta82`（皮肤 `2.0.0~rc167`，`dune-control 1.0.15`，beta82 镜像内置 `dune-features 1.0.1` / `dune-selftest v5.3`；六项验收推荐配合 v5.4 独立脚本，其 20i 自动汇总六项只读证据）
> 本次环境说明：全新直接刷机（非 OTA 升级），仅使用 Emby 观看，无本地 USB/SMB 片源；第 3 项本地/SMB 抽测记 N/A，不判 FAIL。
> 依据：`docs/wb-followup-R222.md` §三、`docs/wb-followup-R225.md` §三
> 用法：刷入 beta82 后按顺序逐项执行，勾选结果并留存日志证据；任一项 FAIL 时附「证据抓取」中的文件回传，不要预先勾选 PASS。
> 状态说明：本表由构建侧整理，六项均为**待真机执行**；构建侧仅完成静态门禁、编译与离线冒烟，不替代真机结论。

---

## 总览

| # | 验收项目 | 覆盖改动 | 结果 | 实测记录 |
|---|---|---|---|---|
| 1 | 升级 / 旧插件清理 | R224 `legacy-addons-stale-cleanup` | ☐ PASS ☐ FAIL ☐ 未测 | |
| 2 | 首次点击「插件管理」 | R223 皮肤 rc167 | ☐ PASS ☐ FAIL ☐ 未测 | |
| 3 | ISO / MKV 单层缓存 | R222 补丁 113 物理移除 `CBlurayIsoCache` | ☐ PASS ☐ FAIL ☐ 未测 | |
| 4 | 播放稳定性复测 | R215 + R222 + R221 累积 | ☐ PASS ☐ FAIL ☐ 未测 | |
| 5 | R219 DTB 日志降噪 | R219 `dtb.img` | ☐ PASS ☐ FAIL ☐ 未测 | |
| 6 | FilteredMovies | R217 / R224 清理与 UI 一致性 | ☐ PASS ☐ FAIL ☐ 未测 | |

---

## 1. 升级 / 旧插件清理（R224）

- **前置条件**：设备上曾装有旧 `plugin.video.emby`、`plugin.video.emby.vfs`、`vfs.stream.fast`、`script.dune-settings`、`script.dune-features`，或旧版 `script.dune-control` / `skin.bluray`；用户 `addon_data` 内有自定义配置。
  - **全新直接刷机例外**：无旧残留时 `legacy-addons-cleanup.log` 不存在属正常；改按「旧 addon ID 均不存在 + `kodi.log` 无多版本 warning + R224 清理脚本隔离回归通过」判定，不因无清理日志判 FAIL。
- **操作步骤**：
  1. 记录升级前 `/storage/.kodi/addons/` 与 `/storage/.kodi/userdata/addon_data/` 清单。
  2. 通过 Recovery 直接刷入 beta82（全新刷机，不走 OTA；旧机 OTA 升级场景才依赖清理日志），开机进桌面，等待 Kodi 完全启动。
  3. 查看清理日志与 Kodi 启动日志。
- **证据抓取**：
  ```sh
  cat /storage/.kodi/temp/legacy-addons-cleanup.log
  grep -iE "FindAddons|duplicate|deprecated" /storage/.kodi/temp/kodi.log | tail -40
  ls -1 /storage/.kodi/addons/
  ```
- **通过判据**：
  - `legacy-addons-cleanup.log` 有 `removed` / `skip` / `keep` 记录；旧 `plugin.video.emby`、`plugin.video.emby.vfs`、`vfs.stream.fast`、`script.dune-settings`、`script.dune-features` 用户目录已删除；低于系统版的用户旧 `script.dune-control` / `skin.bluray` 副本已删除；用户版本高于系统版时保留并记 `keep`；符号链接跳过。
  - `addon_data` 用户配置保留；`kodi.log` 无旧 addon 并存或多版本 `CAddonMgr::FindAddons` warning。
- **结果**：☐ PASS ☐ FAIL ☐ 未测　　**实测记录 / 异常现象**：

---

## 2. 首次点击「插件管理」（R223）

- **前置条件**：清空皮肤设置 `bluray.routed.home`（或全新刷机 / 恢复皮肤默认设置后重启）。
- **操作步骤**：
  1. 确认标记为空：`grep -i routed /storage/.kodi/userdata/guisettings.xml`（无该项）。
  2. 主界面进入「设置 → 系统 → 插件管理」，用遥控按 OK **第一次**点击。
  3. 观察是否停留插件浏览器；再点一次「返回」后再次进入，确认行为一致。
  4. 若列表为空，检查空态提示与「返回主页」按钮。
- **证据抓取**：
  ```sh
  grep -iE "ActivateWindow\(AddonBrowser\)|routed.home" /storage/.kodi/temp/kodi.log | tail -20
  ```
- **通过判据**：
  - 版本 `1.0.1R1beta82`、皮肤 `2.0.0~rc167`；第一次点击直接进入插件界面并停留，不再先闪一下再退回主页；空列表留在窗口内显示空态与返回按钮；无新 `kodi_crashlog*`。
- **结果**：☐ PASS ☐ FAIL ☐ 未测　　**实测记录 / 异常现象**：

---

## 3. ISO / MKV 单层缓存（R222）

- **前置条件**：清空 `kodi.log` 或记录起点行号；准备 4K UHD ISO（含 39–91GB 样本）与 4K MKV，当前环境仅 Emby 源。
- **操作步骤**：
  1. 从 Emby 播放 4K UHD ISO（39GB / 59GB / 91GB），记录起播与拖动表现，抓 `kodi.log`。
  2. 从 Emby 播放 4K MKV，做起播、拖动、快进。
  3. 本地 USB / SMB ISO 抽测：当前无片源，记 **N/A（不适用）**；后续有片源再补测。
- **证据抓取**：
  ```sh
  grep -iE "ISO direct stream mode without separate ISO cache|ISO direct-range mode active|FastVFS: opened|CBlurayIsoCache|enable Bluray ISO cache|CFileCache::Open|using double memory cache" /storage/.kodi/temp/kodi.log | tail -60
  ```
- **通过判据**：
  - Emby ISO 日志出现 `ISO direct stream mode without separate ISO cache` 与 `ISO direct-range mode active`；**不得**出现 `CBlurayIsoCache`、`enable Bluray ISO cache`，也不得出现针对 `emby://` 或 HTTP 视频的外层 `CFileCache::Open` / `using double memory cache`。
  - Emby MKV 仅一路 FastVFS `opened`，无外层 `CFileCache`；起播与拖动正常。
  - 本地 / SMB ISO（可选，当前无片源记 N/A）：如有片源，应可正常播放且无 `CBlurayIsoCache` 相关日志（该缓存已物理删除）；接受直读流式读取，如卡顿则记录样本与日志供后续单独评估是否仅用 Kodi 原生缓存。
- **结果**：☐ PASS ☐ FAIL ☐ 未测　　**实测记录 / 异常现象**：

---

## 4. 播放稳定性复测（R215 + R221 + R222 累积）

- **前置条件**：准备此前出现 `CAMLCodec::GetPicture decoder timeout` 的 F1 ISO 样本。
- **操作步骤**：
  1. 播放该样本约 2–3 分钟，观察起播、卡顿、花屏、声音、DV 显示。
  2. 播放中截图或录屏留证；停播后观察是否正常返回。
- **证据抓取**：
  ```sh
  grep -iE "CAMLCodec::GetPicture|decoder timeout|crashlog" /storage/.kodi/temp/kodi.log | tail -30
  dmesg | tail -80
  ```
- **通过判据**：
  - 无 `CAMLCodec::GetPicture decoder timeout`、无周期性卡顿、无花屏，DV / HDR / 音频输出正常。
  - 若仍复现，附 `dmesg`、`kodi.log`、`kodi.old.log` 与操作时序，转解码 / 显示链路定位（不再归因 VFS 缓存）。
- **结果**：☐ PASS ☐ FAIL ☐ 未测　　**实测记录 / 异常现象**：

---

## 5. R219 DTB 日志降噪

- **前置条件**：beta82 已刷入并正常启动。
- **操作步骤**：
  1. 启动完成后抓 `dmesg` 与自检报告。
  2. 播放一条 DV / HDR 片、切一次音轨、确认 HDMI 输出与音频透传正常。
- **证据抓取**：
  ```sh
  dmesg | grep -iE "aucpu|CLKID_UART_B|wakeup_sample_rate|aml-audio-card,effect|io_hiu_base|amlvecm"
  # 推荐用 v5.4 独立脚本（20i 自动汇总六项只读证据）；也可先跑镜像内置 v5.3
  sh /storage/dune-selftest-v5.4.txt
  sh /usr/lib/coreelec/dune-selftest.sh
  ```
- **说明**：beta82 镜像内置 `/usr/lib/coreelec/dune-selftest.sh`（v5.3）；`/storage/dune-selftest-v5.4.txt` 为站点/聊天提供的 v5.4 副本，`/storage/dune-selftest.txt` 为旧站点下载副本；三者均只读、不改系统。
- **通过判据**：
  - `dmesg` 无 aucpu / CLKID_UART_B / wakeup_sample_rate / aml-audio-card,effect / io_hiu_base / amlvecm 六类旧噪声；播放、音频、HDMI 功能正常，自检无 FAIL。
- **结果**：☐ PASS ☐ FAIL ☐ 未测　　**实测记录 / 异常现象**：

---

## 6. FilteredMovies（R217 / R224）

- **前置条件**：升级 beta82 后已启动 Kodi，`plugin.video.filteredmovies` 为系统 1.6.7 + 0008。
- **操作步骤**：
  1. 打开筛选页面，进入字幕 / 音轨选择器。
  2. 播放影片打开 OSD 与播放速度列表。
  3. 检查旧版插件残留清理日志。
- **证据抓取**：
  ```sh
  grep -iE "filteredmovies-stale-cleanup|legacy-addons-cleanup" /storage/.kodi/temp/*.log | tail -30
  ```
- **通过判据**：
  - 各页面正常进入，无 T9 旧检索入口，UI 与其他页面一致；旧版插件残留清理日志正常；无新 `kodi_crashlog*`。
- **结果**：☐ PASS ☐ FAIL ☐ 未测　　**实测记录 / 异常现象**：

---

## 汇总判定

- **六项全 PASS** → beta82 可进入真机稳定候选，回传勾选表与 `dune-selftest v5.4` 日志包。
- **任一 FAIL** → 回传本表对应项勾选、证据抓取输出、`dune-selftest` 报告、`dmesg` / `journalctl` 片段与复现步骤。
- **回归基线**：同时按 `DuneHD-真机回归矩阵.md` 的 23 条基础项回归；beta82 新增项见第 24 条。

> 构建侧核验（静态，非真机）：11 补丁零 fuzz、35/35 交叉编译检查、全家桶与门禁全绿；未执行真机点击与播放验收。
