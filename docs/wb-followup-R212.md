# WB 交接与构建回执：beta75 合入 R212（v5.2 真机日志降噪 / device-guard /run 兜底 / dovi-loader 守卫 / dune-selftest v5.3）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无完整 CoreELEC 构建树、无真机、无 Kodi 进程）  
目标版本：`1.0.1R1beta75`（由 beta74 升版；**Kodi 补丁不变 `101.50→109+dovi`，无需重编 kodi.bin**；皮肤 `2.0.0~rc166` 不变；`script.dune-control 1.0.14` 不变；`plugin.video.filteredmovies 1.6.7 + 0007` 不变；**dune-selftest `v5.3`**；device-guard/dovi-loader 脚本更新）  
关联：`docs/fix/R212_log_v52_fix.md`、`docs/fix/BETA74_WB_BUILD_RECEIPT.md`、`docs/wb-followup-R211.md`

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R212 源码及 docs 提交）。
2. **增量构建 `1.0.1R1beta75`**（脚本级变更，无需重编 Kodi）：
   - `projects/Amlogic-ce/devices/Amlogic-ng/options` 已把 `DUNE_RELEASE_TAG` 设为 `1.0.1R1beta75`；新增 `release-notes-1.0.1R1beta75`；镜像 tag、`/etc/os-release`、`/etc/release-notes` 必须一致且为 beta75。
   - Kodi 沿用 beta74 产物（补丁序列与 `kodi.bin` SHA `3e8b39d7...51cc8` 不变）；皮肤 rc166、dune-control 1.0.14、FilteredMovies 1.6.7+0007 沿用 beta74。
   - 确认镜像安装树内以下三个脚本为 R212 版本：
     ```bash
     grep -n 'SELFTEST_VER="5.3"' <root>/usr/share/kodi/addons/script.dune-features/scripts/dune-selftest.sh
     grep -n 'STATUS_FALLBACK' <root>/usr/share/kodi/addons/script.dune-features/scripts/device-guard.sh
     grep -n '\[ -b /dev/vendor \]' <root>/usr/lib/coreelec/dovi-loader.sh  # 路径按实际安装位置核对
     ```
     （若脚本实际安装在 `/usr/lib/coreelec/`，以构建树 install 路径为准，确保三处文件均来自 HEAD。）
3. **构建后门禁**（任一 FAIL 阻断发布，建议保存日志回传）：
   ```bash
   bash scripts/smoke-test-dune                 # 预期 FAIL=0；WB 有镜像时 SKIP 应显著减少
   bash scripts/lint.sh -v                       # FAIL=0
   bash scripts/verify-kdk --strict              # errors=0/warnings=0/muted=0
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   # Kodi 未改动，compile_check_all.sh 可按流水线常规复核，无需重编 Kodi
   ```
   预期基线：`smoke-test-dune` PASS=317+（开发机无镜像 SKIP=113；新增 30v R212 后开发机 PASS=319 FAIL=0 SKIP=113，WB 有镜像后 SKIP 减少）；其他门禁与 beta74 一致。
4. **发布站检查与修复**（WB 站点源码位于构建机 `/workspace/firmware-site/`；主页面与独立 `log-paths.html` 均已复核，问题清单见 §四）。beta75 出包后必须同步：
   - 顶部版本/标题/徽章/日期/下载链接/SHA → beta75；beta74 归档；
   - `dune-selftest.txt` 替换为 v5.3（源码 `dune-selftest.sh` 当前 SHA-256 `9ccc348e8bcad2004180de06fe54accc4c3585947c120b6ee09011066e664309`，站点发布为 .txt 时内容保持一致即可），下载链接与文案同步；独立 `log-paths.html` 同步 v5.3 文件名、日志包名与 `/run/device-guard.*` 兜底路径；
   - 更新日志新增 beta75（R212 脚本/自检修复，用户视角），beta74 标归档并保留 R211 说明；
   - 同步清理 §四 中过时/矛盾内容；站点合规口径按要求弱化默认弱口令描述。
5. **真机升级**（保留 `/storage/.kodi/userdata`）后执行 `sh /storage/dune-selftest.txt --no-bundle` 或完整自检并抓日志包：
   - 确认 `/etc/os-release` 为 beta75，selftest 报告头为 `dune-selftest v5.3`，报告名为 `dune-selftest-v5.3-*.txt`，日志包为 `dune-logs-v5.3-*.tar.gz`；
   - `journalctl -b | grep -E 'device-guard|/android/vendor'` 应为 0 条 ro/mount 报错；`lsmod | grep dovi5` 仍加载；
   - 接好 HDMI/电视待 Kodi 启动后，再跑一次自检并抓取新 `kodi.log`；确认默认无 FAIL（仅剩真实环境提示，如电视未开）；确认 `device-guard.status/model` 在 `/flash` 可写后存在，若启动早期只读则 `/run/device-guard.*` 有兜底且日志包采集到。
   - 复测 ISO/MKV（39/59/91GB ISO、MKV）并确认 beta74 R211 日志项与皮肤/FilteredMovies 旧问题不再出现。

## 二、真机验收

1. **版本/门禁**：固件 `1.0.1R1beta75`；selftest `v5.3`；皮肤 rc166 / dune-control 1.0.14 / FilteredMovies 1.6.7+0007 无回退；`smoke-test-dune FAIL=0`、`lint.sh -v FAIL=0`。
2. **启动日志降噪**：journal 无 `device-guard.sh: ... Read-only file system`、无 `dovi-loader: mount: /android/vendor ... does not exist`；dovi5 模块加载正常；`/flash` 或 `/run` 下能看到 device-guard 状态文件且日志包包含。
3. **自检 v5.3**：
   - 无 EDID 时 `Kodi 进程` 为 WARN（不是 FAIL），`/flash` 在 180s 内为 info，不再出现旧 kodi.log 的 `ProbeResolutions failed`/0 TTF 误判；
   - WiFi 国家码依据 dhd 日志 CN 判 PASS（`iw reg get` 为 country 00 不再误报）；
   - 字体资源检查 PASS（`fzltdhk.ttf` 可读且 >1MB，`arial.ttf` 可读）；
   - 若 MyVideos 查询仍失败，报告显示具体异常类型（而非笼统“被占用”）；`mode=ro` 失败时 immutable 回退应可统计。
4. **beta74 R211 回归**（需新 `kodi.log`）：ISO 出现 `skip Bluray ISO cache` / `ISO direct-range mode active` / `skipping ISO/UDF active-area scan` / `PSR15 ... full decoder set`，无 `CBlurayIsoCache` 统计、无第二路 ActiveArea FastVFS、无批量 worker reset；MKV 正常。
5. **既有问题回归**：新 `kodi.log` 不再出现 `DefaultBackground` invalid include、`FilteredMovies ... database is locked`（若出现 `SQLite video library busy ... JSON-RPC fallback` 属补丁 0001 预期降级，不空白海报墙）。
6. **发布站一致性**：主站与 `log-paths.html` 均为 beta75 / selftest v5.3；下载包、SHA、更新日志、功能总览/能力边界/决策树/回归矩阵版本口径一致；旧 beta 状态统一为历史归档；不再展示默认明文弱口令。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | R212 源码提交见 `git log --oneline` 最新两笔（源码 + docs；前置 beta74 源码 `cce937e4f5`，构建回执见 `docs/fix/BETA74_WB_BUILD_RECEIPT.md`） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta75`；Kodi 补丁不变 `101.50→109+dovi`（无需重编）；皮肤 `2.0.0~rc166`（不变）；`dune-control 1.0.14`（不变）；FilteredMovies `1.6.7+0007`（不变）；**dune-selftest v5.3** |
| 本轮源文件变更（开发侧已填） | `packages/addons/script/dune-features/scripts/device-guard.sh`、`.../dune-selftest.sh`（v5.3）、`projects/Amlogic-ce/packages/linux-drivers/amlogic/opentee_linuxdriver/scripts/dovi-loader.sh`、`projects/Amlogic-ce/devices/Amlogic-ng/options`（beta75）、新增 `release-notes-1.0.1R1beta75`、`scripts/smoke-test-dune`（30t/30u 对齐 + 30v）、`README.md`、`docs/fix/R212_log_v52_fix.md`、`docs/wb-followup-R212.md` |
| 审计结论（开发侧已填） | 日志包当前 boot（beta74）无 HDMI EDID，Kodi 处于 R164 91s 等待期；v5.2 自检 1 FAIL/2 WARN 为误判；旧 kodi.log 是 beta71 旧日志，旧问题 DefaultBackground/FilteredMovies 锁库/ISO 缓存扫描均已由 rc156/FilteredMovies 0001/R211 修复；当前源码仅 3 个脚本级问题（device-guard ro 写失败、dovi-loader /dev/vendor mount、selftest 误判与噪声）已修复 |
| 开发侧本地门禁（已填） | `sh -n` 3 脚本通过；mock sysroot 复测 v5.3：旧日志 beta71≠beta74 跳过，`/flash` 83s 记启动收尾 info，最小 mock PASS=12 WARN=27 FAIL=0（WARN 为缺硬件/服务文件）；`lint.sh -v` FAIL=0/SKIP=1；`verify-kdk --strict` 0/0/0；skin_audit/verify-skin-clean/skin_button_contract 全过；`smoke-test-dune` PASS=319 FAIL=0 SKIP=113（无镜像产物）；未交叉编译/未真机验证 |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 是否沿用 beta74 kodi.bin/rc166/control 1.0.14/FilteredMovies 1.6.7+0007（WB 填） | |
| 安装树校验：options+os-release+release-notes=beta75；selftest v5.3；device-guard STATUS_FALLBACK；dovi-loader vendor 守卫（WB 填） | |
| `smoke-test-dune` / `lint.sh -v` / `verify-kdk --strict` / 皮肤门禁（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 站点主页面 + `log-paths.html`：beta75、selftest v5.3 文案/SHA/下载链接、更新日志、§四问题清单修复（WB 填） | |
| 真机版本 beta75 / v5.3；journal 无 ro/mount 报错；dovi5 加载；device-guard 状态文件采集（WB/用户填） | |
| 真机 selftest v5.3 结果（无 EDID 场景 FAIL=0；WiFi CN PASS；字体 PASS；旧日志跳过/新日志判定）（WB/用户填） | |
| 真机新 kodi.log：R211 ISO/MKV 日志项 + DefaultBackground/FilteredMovies 旧问题不再出现（WB/用户填） | |
| 真机回归 beta74 R211 与 beta72/73 功能矩阵、日志/截图回传路径（WB/用户填） | |

## 四、发布站检查结论（主页面 + `log-paths.html`）

> 站点为 JS/静态单页，主页面约 117 KB 包含 download/changelog/features/guide/decision tree/regression matrix/dovi5 provenance/log paths 全部 tab；另有独立 `log-paths.html`。当前站点源码不在本 VM（`/workspace` 为空），需 WB 在构建机 `/workspace/firmware-site/` 修复并重新生成。以下为逐项复核结果：

### A. 首页（`index.html`）

| 序号 | 问题 | 修复要求 |
|---|---|---|
| A1 | 「四、交付与升级」表格仍只列 beta65（标当前）/beta63/62/59/58/57/56，完全缺少 beta74/73/72/71/70 等近期包 | 更新为 beta75 当前 + beta74/beta73/beta72/beta71 近期归档；旧包归历史；beta67、beta58 标注“勿用/已知问题” |
| A2 | 更新日志状态文案自相矛盾且重复：beta72 正文写“当前对外下载为 beta73”，末尾又有“状态：已归档，当前对外下载为 beta72”；beta71 写当前 beta72；beta70 写当前 beta71；beta69 写当前 beta70；beta68 写当前 beta69；beta67 写升级 beta68；beta66 写当前 beta68；beta63/62 写当前 beta65；beta65 写当前 beta68 | 历史版本统一为“历史归档（仅记录当时版本）”；当前仅 beta75（构建前暂为 beta74）标“当前发布”；删除重复状态行与互相矛盾的“当前对外下载为…” |
| A3 | 自检脚本说明仍围绕 v5.0/v5.1/v5.2，`dune-selftest.txt` SHA 仍是 v5.2 的 `fa2d0ae5...893d`；文案混用“仍是 v5.1/保持 v5.1” | 全站统一为 `v5.3`，说明 R212 降噪/旧日志识别/字体检查；下载文件名/链接与 SHA 用新 v5.3 实际文件计算；删除 v5.1/v5.2 当前口径表述 |
| A4 | 下载区写“8080 默认开启（kodi/kodi）是正常的”，历史章节也展示默认弱口令 `kodi/kodi` | 移除明文默认密码；改为“8080 服务默认开启并启用认证，请在设置中确认/修改账号密码；对外暴露前建议改强密码”，历史章节加“当时口径，当前以顶部安全说明为准” |
| A5 | 刷机后入口文案仍写「插件 → 程序 → DuneHD 增强功能」即可使用新增菜单 | 更新为实际入口：`设置 → 系统（系统运维与诊断 / 备份与恢复）`、`设置 → 媒体库 → Emby`、`DuneHD 增强功能`，与 beta72+ 菜单结构一致 |
| A6 | 「固件功能总览」仍标 `1.0.1R1beta61` / 皮肤 `rc138` / beta65 统一版本线；能力边界表仍写 Emby“全量扫描同步、暂无增量同步与播放进度回写”；音频写“当前 BluRay 皮肤 rc138”；决策树页仍标 beta61；回归矩阵标题“每版必跑 22 条”与末尾“全部 20 条通过”矛盾 | 统一为 beta75 / 皮肤 rc166 / control 1.0.14 / FilteredMovies 1.6.7+0007；Emby 能力改为增量同步+WebSocket 变化推送+扫描进度（播放进度回写按已实现范围如实写）；决策树标 beta75；回归矩阵条数统一（以实际清单为准，建议 22 条） |
| A7 | beta55~beta54 等历史章节保留“8080 默认关闭+强制认证”旧口径，与当前默认开启矛盾 | 标注“历史口径已变更，当前见顶部/下载区安全说明”，不改写当时事实 |
| A8 | beta74=R211 与 WB 回执一致（tar `6d5af90c...612c`、img.gz `b154e3ac...6ac8`）；站点尚无 beta75/R212 内容 | beta75 构建后新增 beta75 段（R212 日志降噪 + selftest v5.3，Kodi/皮肤沿用 beta74），beta74 归档；下载/SHA/日期同步，保持三方一致 |

### B. 独立页（`log-paths.html`）

| 序号 | 问题 | 修复要求 |
|---|---|---|
| B1 | 全页多处写 `v5.2`：`/storage/dune-selftest.txt`（当前 v5.2）、`/storage/dune-selftest-v5.2-<时间戳>.txt`、日志包 `dune-logs-v5.2-*.tar.gz`、开头“随 beta74 发布”、结尾“按 1.0.1R1beta74 源码核对；对外版本只认 beta74” | 改为 `v5.3` / `dune-selftest-v5.3-<时间戳>.txt` / `dune-logs-v5.3-<时间戳>.tar.gz`；版本口径改为 beta75（或按站点当前发布版本动态生成） |
| B2 | 第⑦节只写 `/flash/device-guard.status`、`/flash/device-guard.model` | 补充 R212 兜底路径：启动早期 `/flash` 只读时写入 `/run/device-guard.status`、`/run/device-guard.model`，日志包会优先采集 `/flash`，缺失则采集 `/run`；并注明系统状态非设备绑定文件 |
| B3 | 第⑧节自检说明仍称“脚本当前 v5.2…v5.2 跟随 beta72…” | 更新为 v5.3：新增升级前旧 kodi.log 识别、HDMI EDID 等待期降噪、boot-trace 180s 内 `/flash` rw 记 info、dhd CN 优先、字体资源检查、MyVideos 异常类型与 immutable 回退 |
| B4 | 第⑨节“新功能状态与配置 beta52~beta74 新增”、第⑩节“beta74 源码核对” | 更新范围到 beta75；其余路径经核对与当前源码一致，无需改动 |
| B5 | “真机执行 `sh /storage/dune-selftest.txt` 跑完生成 `/storage/dune-logs-v5.2-时间戳.tar.gz`” | 同步为 v5.3 日志包名称；推荐反馈流程与首页下载一致 |

### C. 合规与安全

- 站点/README 避免明文默认弱口令、敏感令牌/URL；日志示例已脱敏（不出现 token/密码/完整签名 URL）。
- 站点“内容可能含违规信息”类提示若在 Gitee 仍出现，继续按前序 README/文档合规口径处理（WB 本轮顺手复核站点文本无敏感政治/违规词）。

## 五、限制说明（不虚报）

- 本机无交叉工具链/完整构建树/真机：**未重编镜像、未真机验证 beta75、未交叉编译 Kodi**；`compile_check_all.sh` 在开发机 SKIP（退出码 3），beta75 未改 Kodi，只需 WB 走现有流水线确认。
- v5.3 mock 验证基于从日志包重建的最小 sysroot，不等价于真机 full image 验证；真机最终结论以 WB/用户回传的 v5.3 日志包为准。
- 发布站源文件不在本 VM，无法直接部署；§四清单交 WB 在 `/workspace/firmware-site/` 修改并重建站点。当前站点仍是 beta74 + selftest v5.2，属已发布事实，不虚报为已更新。
- DuneRemote APK 仍按用户红线未处理；此前 beta72 遗留项（OTA 说明、保留影库恢复出厂、HDMI-CEC/休眠定时/家长锁、海报墙密度等）不在本轮范围。

## 五、WB 构建回填（2026-12-22，beta75 增量编译完成）

> 完整构建事实见 `docs/fix/BETA75_WB_BUILD_RECEIPT.md`，日志在 `cache/incremental-beta75-20261222/`。本轮为**增量编译**（重装 dune-features/opentee_linuxdriver/kodi 三包），非全量 clean build。

| §三 项 | WB 回填 |
|---|---|
| 构建机 / 时间 | WB 构建机，2026-12-22 21:19–21:43 |
| 拉取的 commit | `1c0686dcb2`（R214 源码；含 R212 `ebc4074b22`、R213 `4e27965437`） |
| 是否沿用 beta74 kodi.bin/rc166/control/FilteredMovies | 皮肤/control/FilteredMovies 沿用 beta74 未回退；**kodi.bin 因删 install_target stamp 被重编**（`3e8b39d7`→`52d2949f`），补丁 109 五字符串完整、ABI `0x12887d8` 不变，同源码重建、无功能变更 |
| 安装树校验（beta75 / v5.3 / STATUS_FALLBACK / vendor 守卫） | 全部通过（脚本实际在 `/usr/lib/coreelec/`）：dune-selftest `SELFTEST_VER=5.3` + R214 检查 2 处、SHA `0d839cfb...48275`；device-guard STATUS_FALLBACK 5 处；dovi-loader vendor 守卫 3 处；release-notes beta75 + R212/R214 |
| smoke / lint / verify-kdk / 皮肤门禁 | PASS=438 FAIL=0 SKIP=29；FAIL=0 SKIP=0 ×2；0/0/0 PASS；skin_audit 全过 / verify-skin-clean PASS / skin_button_contract PASS 78 |
| scripts/image release RC / mkimage RC | 0（增量 14m52s）/ 0（1m16s） |
| 镜像 tar / img.gz 大小与 SHA-256 | tar 258M `af9bad1a...d0ea`；img.gz 236M `8db9208d...8d01` |
| 站点主页面 + log-paths.html：beta75 / v5.3 / §四问题清单修复 | 已同步：以 R213 重写稿为源升级 beta75，去口语化/状态统一/去明文弱口令/v5.3/矩阵/dovi5 路径修正全部落实；selftest.txt 换 v5.3（`0d839cfb...48275`），站点 SHA 与文件一致；§四 A1–A8/B1–B5/C 全项核对无旧口径 |
| selftest SHA 差异说明 | 交接单 `9ccc348e...664309` 为 R212 阶段值；R214 加「disp_cap 兜底 R214」检查后源码 SHA 变 `0d839cfb...48275`，站点/安装树/源码统一用实际值 |
| 真机版本 / journal / dovi5 / 状态文件 / selftest v5.3 | 待用户真机执行（§二、矩阵第 23 条） |
