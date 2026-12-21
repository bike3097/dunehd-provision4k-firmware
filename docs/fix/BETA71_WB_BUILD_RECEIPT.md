# beta71 构建与发布回执（WB）

日期：2026-12-21
仓库分支：`coreelec-21-cpm`
对外版本：`1.0.1R1beta71`（版本单点由 beta70 升级，R183–R190 纳入本版）
依据文档：`docs/wb-handoff-consolidated-R190.md`
执行方式：**强制 clean build Kodi**（改了 C++ 补丁 + 新增内核补丁，禁止复用 beta70 的 kodi.bin）；皮肤 rc153、dune-control 1.0.10、dune-features 强制重装。

## 一、本轮纳入的变更

从 GitHub 官方 IP SSH 别名快进合并 8 个提交（无分叉，基线 `ce53e4e203` → `c6076ba488`）：

| 提交 | 内容 | 影响 |
|---|---|---|
| `72a56d5bc8` R183 | Emby 重复/失效 TV show 行清理与日志 | Kodi Emby 补丁 |
| `33f8baccf7` R184 | Emby 播放缓存清理/单条失效重试、孤儿路径回收 | Kodi Emby 补丁 |
| `9f8dd25227` R185 | 新增 `kodi-105-video-nav-info-click.patch`，海报墙点击进详情页 | Kodi 内核补丁 |
| `4209904a9d` R186 | 详情页 UI/按键重构、收藏切换、dune-control 1.0.10 | 皮肤 + dune-control |
| `a9f2c016e9` R187 | 主界面 OPPO UDP-203 布局 + 圆形玻璃电源 | 皮肤 |
| `b8aba41b64` R188 | 左上 oppo 字标 192×30 | 皮肤 |
| `7e701ce795` R189 | 公共 OppoWordmark 统一三处字标 | 皮肤 |
| `c6076ba488` R190 | 审计清理、compile_check_all 纳入 kodi-105 | 皮肤 + 工具 |

皮肤 `2.0.0~rc148` → `2.0.0~rc153`，dune-control `1.0.9` → `1.0.10`，dune-selftest 仍 v5.1（随 R183–R190 适配更新，SHA 变）。

## 二、P0-1 源码核对（全部通过）

- 皮肤 rc153、dune-control 1.0.10 版本号到位
- R183/R184 补丁字符串 `PurgeOrphanedEmbyPaths` / `InvalidatePlaybackCache` / `ClearPlaybackCache` 在 kodi-102 补丁中
- R185 新补丁 `kodi-105-video-nav-info-click.patch` 存在，逻辑为普通 list/panel 执行 `<onclick>` 并跳过父目录项
- R164 禁 LTO/ICF 仍生效（`PKG_KODI_USE_LTO=""`、`-fno-lto -fno-ipa-icf`）

## 三、P0-2 强制 clean build Kodi

- 清理：Kodi 源码/build/stamp/install_pkg + 皮肤/dune-control/dune-features 三包 stamp/build
- release（clean build）rc=0，耗时约 15 分钟；kodi-102-native-emby.patch 与 **kodi-105-video-nav-info-click.patch 均应用成功**，`patching file xbmc/guilib/GUIBaseContainer.cpp` 落地，零 FAILED/零 rej
- kodi.bin 时间戳 **14:54**（晚于清理时间 14:40，确认重编，非 beta70 复用）
- 升 beta71 版本点后增量 release（40 秒）+ mkimage（约 1 分钟）均 rc=0，kodi.bin 时间戳未变（复用干净编译产物）
- ABI 门禁地址 `PersistSettings=0x1287a28`（beta70 为 0x1286c28）**变化**，再次确认 kodi.bin 重编

## 四、P0-3 产物级验证

- os-release / release-notes 均为 `1.0.1R1beta71`
- 镜像内皮肤 `2.0.0~rc153`、dune-control `1.0.10`
- kodi.bin 含 R183 字符串 `cleanup scanned {} TV show rows, removed {} stale/duplicate TV show rows`、R184 字符串 `playback cache cleared/invalidated`、`reopened Emby item ... after playback cache invalidation`、`orphaned Emby files and empty paths`
- oppo_wordmark.png 实测 **192×30**；旧 `detail_brand_oppo_cinema.png` 已删除
- 4 个内置插件全部进镜像（zh_cn / filteredmovies / tinyppi / sidedata）
- 镜像内 selftest 与源码一致

## 五、产物 SHA-256

| 文件 | SHA-256 |
|---|---|
| Dune-HD-Pro-Vision-4K_1.0.1R1beta71.tar | `29961637a5ac52a5e76b188164707d8edbdacbb61094c96d0cf99e43ac6e479e` |
| Dune-HD-Pro-Vision-4K_1.0.1R1beta71-Generic.img.gz | `8682182ed05190829d4899a19ce13abd1bb8fbc78731b2b4e220468c7bf3db90` |
| dune-selftest.txt（v5.1，R183–R190 适配） | `e64979946e369041ebdf23e1ef03d215347ff555453cb9654a5b4a0c9ff0760a` |

## 六、门禁复测（P0 全部通过，零回归）

| 门禁 | 结果 |
|---|---|
| compile_check_all（三补丁含 GUIBaseContainer.cpp） | **23/23 通过**（较 beta70 的 21/21 增 2，含 kodi-105） |
| verify-kodi-bin.py ABI | PASS（self-test + kodi.bin） |
| lint.sh -v（两轮） | 两轮均 FAIL=0 SKIP=0（host + cross ASan 各 8 组） |
| asan-aarch64.sh（两轮） | 两轮均 PASS（8 组参数） |
| smoke-test-dune（镜像级） | PASS=414 FAIL=0 SKIP=29 |
| verify-kdk | PASS（errors=0 warnings=0 muted=0） |
| skin ant validate/audit/kdk | BUILD SUCCESSFUL（focus 201 项失败 0） |
| skin_button_contract | PASS (78 checks) |
| verify-skin-clean | PASS（include 55 / media 110 全引用 / 0 死项） |
| run_tests | PASS=78 FAIL=0 |
| compile_check_dvl5 | 2/2 通过 |
| fastvfs | PASS=36 FAIL=0 |

smoke 较 beta70（410）新增 4 条，为 R183–R190 界面/补丁断言。

## 七、发布

- 新产物已复制到 `/workspace/firmware-site/`
- `build.py`：下载区两处 beta70→beta71 + SHA、标题/版本徽章、对外版本口径、日志路径版本标注、selftest SHA 全部更新
- 更新日志：新增 beta71 段（R183–R190 用户视角说明，去 AI 味、不写编译测试内容），beta70 段改历史归档，头部版本口径/对应关系同步
- 真机回归矩阵：新增第 19 条（R183–R190 验收），18 条→19 条，selftest SHA 更新
- `index.html` / `log-paths.html` 已重生成；beta71 下载链接 4 处、beta70 旧下载链接 0、旧 selftest SHA 0、版本徽章/日志段到位

## 八、待用户处理

- 真机验收 19 条，重点：§3.1 海报墙点片进详情页（最高优先，R185 内核补丁）、§3.2 详情页按键/收藏、§3.3 首页两主题与 oppo 字标尺寸、§3.4 Emby 旧链接清理后的播放与数据库完整性
- 日志脱敏后再回传（无 api_key / X-Emby-Token / 账号密码 / 签名 URL 明文）

## 九、日志归档

原始日志缓存在 `cache/cleanbuild-beta71-20261221-143920/`（按用户要求缓存在项目 cache），关键日志同时归档到 `docs/fix/logs/beta71/`（18 个日志；各文件角色、升级前后日志区分见该目录 `README.md`）。

## 十、第三方告警说明

历史第三方告警（tinyxml2 `_pool`/printf portability、上游 addon Python/Shell 告警等）不属本轮新增，lint 汇总 FAIL=0（这些属仓库既有提交项，不阻断），沿用 `docs/wb-full-sweep-handoff.md` / `docs/wb-handoff-consolidated-R159.md` 处理口径，本轮接受、不阻塞 beta71。

## 十一、R191 审计补注（文档整理，不涉及固件代码）

- 已重命名易误读的日志：`release.log` → `release-cleanbuild-before-beta71-tag.log`（升版本号前 clean build，目标名仍为 beta70）；`release-beta71.log` → `release-incremental-beta71.log`；`mkimage.log` → `mkimage-before-beta71-tag.log`；`mkimage-beta71.log` → `mkimage-final-beta71.log`。详见 `docs/fix/logs/beta71/README.md`。
- 本回执中 summary-only 门禁日志（ASan 两轮、lint 两轮、ABI、按钮契约、皮肤清理）的原始输出，以及仓库外 `/workspace/firmware-site/` 的站点发布校验证据，本机无法核实；补齐要求见 `docs/wb-followup-beta71-R191.md`，请 WB 按该文档处理。

## 十二、R191 证据补齐补注（WB 已执行，2026-12-21）

> 仅追加，不改写 §一–§十一 的历史结论。

- **§一 原始门禁日志（方案 A 已执行）**：对当前 beta71 源码/产物（`head=fb1172e457`、`kodi.bin SHA=076ecb33...af3`、镜像 tar `29961637...e479e` / img.gz `8682182e...db90`）重跑 7 组门禁，完整 stdout+stderr 落盘为 `docs/fix/logs/beta71/*-raw.log`，每份头部含命令/退出码/本地+UTC 时间/HEAD/产物 SHA，原摘要文件保留。结果全通过：ASan 两轮 PASS 8 组、lint 两轮 FAIL=0 SKIP=0、ABI PASS（PersistSettings=0x1287a28）、按钮契约 PASS 78、皮肤清理 PASS（include 55 / media 110）。
- **§二 站点发布校验证据（已归档）**：`site-verify.log` + `site-beta71-diff.txt`（及 `.gz`）。站点实测 build.py SHA `61c5c3b5...23fb7`、index.html SHA `86996db8...9863f`、log-paths.html SHA `58e15d56...5032a`、dune-selftest.txt SHA `e6497994...0760a`；beta71 产物与固件仓库一致；index.html beta71 计数 9、beta70 旧下载链接 0、旧 selftest SHA 残留 0。站点目录位于 `/workspace` 仓库（0 提交、无独立提交号），按文档 §二 第二项以快照+SHA 方式归档。
- **结论**：`docs/wb-followup-beta71-R191.md` §一、§二 的 WB 补齐项均已关闭，未发现旧链接残留或站点未同步问题；§三无需修改项已由远端完成。无固件代码改动、未重新构建镜像。真机 19 条验收仍由用户侧执行（不属本仓库修改项）。
