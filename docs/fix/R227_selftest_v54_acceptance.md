# R227：dune-selftest v5.4 — beta82 六项真机验收只读证据

日期：2026-12-23
目标固件：`1.0.1R1beta82`（已构建镜像仍为 `dune-features 1.0.1` / `dune-selftest v5.3`；本脚本可独立下载到 `/storage` 在 beta82 真机运行，不要求重编镜像）
源码版本：`dune-selftest v5.4`，`dune-features` 包版本 `1.0.2`（随下次 WB 构建进入镜像）

## 一、为什么需要 v5.4

v5.3 已有原生 Emby/FastVFS、R219/ABI/焦点/日志脱敏等检查，但无法把 beta82 六项验收证据集中汇总：
没有「旧插件残留 + FindAddons 多版本 warning」的显式判定，没有 R223 `AddonBrowser.xml` 静态检查，没有旧 ISO 页缓存/`decoder timeout` 的验收级判定，也没有 R219 六类 `dmesg` 噪声 0 命中检查。用户手机端无法切本地，需要用真机脚本走「手机 SSH 连设备执行」的验收方式，因此补齐为 v5.4。

## 二、v5.4 新增 20i 只读验收证据

仍保持只读、无交互、不改系统、不播放、不点击：

| 验收项 | 20i 自动检查 | 人工确认部分 |
|---|---|---|
| 1 升级/旧插件清理 | 系统/用户 addons 目录无 5 个旧 addon ID；`legacy-addons-stale-cleanup` 与 `filteredmovies-stale-cleanup` 可执行；系统 FilteredMovies >=1.6.7 且无用户副本；`kodi.log`/`kodi.old.log` 无 `already present with higher version` 等多版本 warning；`addon_data`/清理日志为可选信息 | 全新刷机无旧残留时无清理日志不判 FAIL；旧机升级才看 removed/keep/skip 记录 |
| 2 首次点击插件 | `skin.bluray/1080p/AddonBrowser.xml` 无 `onload` / `ActivateWindow(Home)` / `bluray.routed.home`；皮肤 rc167+；检查 `bluray.routed.home` 历史标记；日志有 AddonBrowser 记录则 PASS | 首次用遥控 OK 点击「插件管理」是否直达并停留、空列表空态与返回按钮 |
| 3 ISO/MKV 单层缓存 | `kodi.log`/`kodi.old` 中旧 ISO 页缓存标记 0 命中；统计 `ISO direct stream mode without separate ISO cache` / `ISO direct-range mode active`、FastVFS 路由/旁路；对 `CFileCache::Open` / `using double memory cache` 命中给 WARN 供人工核对来源 | Emby 4K UHD ISO（39/59/91GB 样本）与 4K MKV 起播/拖动；本地 USB/SMB 无片源记 N/A |
| 4 播放稳定性 | 统计 `EmbyService: resolved playback for`、`CAMLCodec::GetPicture.*timeout` / `decoder timeout`；命中 timeout 判 FAIL | F1 ISO 播放 2–3 分钟观察卡顿/花屏/DV/音频/HDMI |
| 5 R219 DTB 降噪 | `dmesg` 对 `aucpu|CLKID_UART_B|wakeup_sample_rate|aml-audio-card,effect|io_hiu_base|amlvecm` 0 命中判 PASS，命中判 FAIL | HDMI/音频/遥控/USB/WiFi 功能回归 |
| 6 FilteredMovies | 复用验收 1 的版本/残留/清理脚本检查，统计 `kodi.log` 中 `plugin.video.filteredmovies` 记录 | 筛选页、字幕/音轨选择器、OSD、播放速度列表样式与无 T9 |

同时日志包补采 `/storage/.kodi/temp/legacy-addons-cleanup.log`（存在才采集，缺失不计 MISS）。

## 三、今晚验收操作顺序（仅 Emby，手机 SSH 执行）

1. 全新刷入 beta82（不走 OTA），完成开机向导、联网、开启 SSH；配置 Emby 服务器并完成一次同步，确认库中可见 4K ISO/MKV 与 F1 ISO 样本。
2. 用手机 SSH 应用连接设备后，把 v5.4 脚本放到 `/storage/dune-selftest-v5.4.txt`（或直接覆盖 `/storage/dune-selftest.txt`）。
3. 依次操作：
   - 第 2 项：主界面 → 设置 → 系统 → 插件管理，遥控 OK **第一次**点击，确认进入并停留；返回后再进一次。
   - 第 3/4 项：播放 Emby 4K UHD ISO（39/59/91GB 样本），拖动、快进；再播 4K MKV；再播 F1 ISO 约 2–3 分钟，观察花屏/卡顿/DV/HDR/音频；本地 USB/SMB 无片源记 N/A。
   - 第 6 项：打开 FilteredMovies 筛选页、字幕/音轨选择器、播放 OSD、播放速度列表。
   - 第 5 项：启动后自动采集，只需确认 dmesg 六类旧噪声为 0。
4. 运行：
   ```sh
   sh /storage/dune-selftest-v5.4.txt
   ```
   产出 `/storage/dune-selftest-v5.4-*.txt` 报告与 `/storage/dune-logs-v5.4-*.tar.gz` 日志包；把报告/日志包和必要的画面截图发回，由我判读并填六项验收表。
5. 第 1 项全新机无旧残留：20i 检查「旧 addon ID 均不存在 + 无多版本 warning + 清理脚本可用」即可；同时可在设备 `/tmp` 用 R224 清理脚本做隔离回归（不触碰真实 `/storage/.kodi/addons`），R224 隔离回归已由 `smoke-test-dune` 覆盖，真机侧只需提供 20i 输出。

## 四、复测结果

- `smoke-test-dune`：**PASS=333 FAIL=0 SKIP=113**；新增 R227 门禁，含 v5.4 正/负 mock（正向验证六项 PASS 判定，负向验证旧插件、R223 onload、旧缓存/decoder timeout、R219 噪声都能报 FAIL/WARN）。
- `lint.sh -v`：**FAIL=0 SKIP=0**；Shell 全家桶 `bash -n` / `dash -n` / `shellcheck` 通过，Python/C/ASan/aarch64/kdk 全绿。
- `verify-kdk --strict`：**errors=0 warnings=0**。
- `audit-extra-scope.sh`：**FAIL=0 SKIP=1**（仅 `filteredmovies-source` 因本机无外网源码包跳过；python-ruff/xml/ant/dtb/aarch64 全 PASS）。

## 五、说明

- beta82 已构建镜像内仍是 v5.3；v5.4 独立脚本与 beta82 运行时代码兼容，只读不改系统。`dune-features 1.0.2` 会在下次 WB 构建时进入镜像，无需为今晚验收重编镜像。
- v5.4 仍不自动点击 UI、不播放视频、不修改系统；第 2/3/4/6 项的画面与听感需人工确认，脚本负责收集可判定的日志与静态证据，避免只凭主观描述下结论。