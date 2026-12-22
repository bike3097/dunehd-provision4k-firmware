# WB 交接：发布站四个页面内容检查与文案修订（#highlights / #features / #guide / #logs）

日期：2026-12-22  
对象：`https://a306768c82f888957.app.workbuddy.host/?sharecode=VJLRPHHBVY`（以 2026-12-22 抓取的线上静态页为底稿）以及独立页 `log-paths.html`。  
产物：
- `docs/site/r213/index.html`：修订后的整页源码（五个 tab 结构、CSS 与 JS 未改，仅改内容；下载区自检卡片同步为 v5.3）。
- `docs/site/r213/log-paths.html`：与 `#logs` 同步后的独立日志路径页。
- 独立分发脚本：`packages/addons/script/dune-features/scripts/dune-selftest.sh`（v5.3，SHA256 `9ccc348e8bcad2004180de06fe54accc4c3585947c120b6ee09011066e664309`）。

> 当前开发环境没有 workbuddy.host 发布权限，也没有 `/workspace/firmware-site/` 站点工程；**线上页面尚未替换**。请 WB 把上述两个 HTML 合入站点工程并重新发布，同时把站点 `/dune-selftest.txt` 换成 v5.3 脚本（否则页面上的 v5.3 文案/SHA 与实际下载文件不一致）。

## 一、检查结论与已修正问题

### 1. #highlights（更新亮点）

- 顶部删除口语化、拟人化宣传句，改为版本/平台/禁用版本/内部 R 编号对应关系的客观说明。
- **事实错误**：`beta72` 一节前后出现两条矛盾状态（正文“当前对外下载为 beta73”，末尾又写“当前对外下载为 beta72”）；已删除重复状态，所有旧版本统一标为“历史版本（当前为 beta74）”。
- **版本归属错误**：`beta68` 重复写入了 4 条实际属于 beta69（R171–R176）的改动（Vivid+、Emby 窗口冲突、Emby ISO 路径、播放日志）；已从 beta68 移除，保留在 beta69。beta68 只保留 LTO 函数合并、向导焦点、无 EDID 等真实内容。
- 删除 beta71 / beta70 / beta69 中“自检脚本仍是 v5.1，站点保持 v5.1”的过时说明；beta67 提示由“升级到 beta68”改为“直接升级到 beta74”。
- 旧历史段落中 12 处“设计红线延续…”和“边界说明：本轮仅改…不触碰任何红线”等模板句已清理；标题“附·上一版更新亮点（betaXX）”统一为“betaXX（…，历史版本）”；删除历史中明文默认弱口令，改为“默认账号密码”。
- beta74～beta68 八个近期版本按“事实、改动、影响、升级注意”重写，去掉“老毛病 / 偷偷开第二条通道 / 不痛快 / 一眼”等营销和口语化表达；事实与 `release-notes-1.0.1R1beta74` 及源码 patch 对齐。
- 其余旧历史仍保留原技术事实，只做标题与模板句清理，不改结论。

### 2. #features（固件功能总览）

- 版本口径从 `1.0.1R1beta61` / 皮肤 `rc138` / `beta65` 统一更新为 `1.0.1R1beta74`、皮肤 `2.0.0~rc166`、dune-control `1.0.14`、FilteredMovies `1.6.7+0007`；自检独立说明为 v5.3（R212，beta75 将内置）。
- 修正 Emby 能力描述：不再是“全量扫描同步、暂无增量同步与播放进度回写”；改为 R197 的本地索引/游标 + 开机轻量对账 + WebSocket 变化监听（断线重连、5 分钟兜底、保留手动全量重建），以及 R207 的播放进度/收藏相对基线回写。
- 补充 R211 的 ISO / MKV 缓存说明（跳过 CBlurayIsoCache、direct-range、跳过 ActiveArea、PSR15 音频能力）。
- 8080 描述去掉明文 `kodi/kodi` 弱口令，改为默认启用并开启认证，提示首次使用在设置中核对/修改账号密码，仅限可信局域网。
- 重写整页文案：去掉“开箱即用 / 一眼可辨 / 整条链路打通 / 全开”等绝对化、AI 式排比和长版本沿革，改为按“画质 / 音频 / 播放与媒体库 / 网络 / 系统”分组的功能、前提、限制说明；能力边界表同步修正 Emby 与 8080 两行。

### 3. #guide（决策树 / 回归矩阵 / dovi5 校验）

- 版本从 `1.0.1R1beta61` 更新到 `1.0.1R1beta74`；菜单入口改为实际路径（DV / VS10 / AI PQ 在 `DuneHD 增强功能`，高级参数在 `dovi5.conf`），不再写“所有开关都在 DuneHD 增强功能或 dovi5 配置”。
- “名词速查（一句话版）”改为“名词说明”；去掉 ❌/✅ 模板式误区，改为三条直述说明；修正“改完立即生效”的误导为重启或重新播放后生效。
- **回归矩阵**：标题和清单为 22 条，但判定规则错写“全部 20 条通过”；已改为“22 条全部通过”。指向自检的 `v5.1` 全部改为 `v5.3`；第 12 条自检 SHA 更新为 `9ccc348e8bcad2004180de06fe54accc4c3585947c120b6ee09011066e664309`；删去冗长的版本沿革说明，改为 v5.3 新增检查项概述。
- **dovi5 校验**：修正混淆——模块校验看 `/storage/dovi5.log`（轮转 `/storage/dovi5.1.log`），`/storage/dovi5-apply.log` 只记录 FEL/输出模式的 sysfs 参数应用；原文把 `/storage/.kodi/temp/dovi5-apply.log` 当成校验日志，路径和用途都错。运行时文件明确为 `/storage/.dovi5/dovi5.ko`，`/storage/.config/dovi5.ko` 只是可选覆盖输入。
- 移除“双包并列”小节里与当前版本无关的 beta10 镜像旧 SHA 混排，仅保留 dovi5 blob 固定校验值，包 SHA 指向下载页。

### 4. #logs（日志路径）

- 全页 `v5.2` 报告/日志包名、路径和说明更新为 `v5.3`（`dune-selftest-v5.3-<时间戳>.txt`、`dune-logs-v5.3-<时间戳>.tar.gz`、`dune-selftest.txt` v5.3 R212）；重写第 ⑧ 节自检说明，删去历史版本堆叠。
- 第 ⑦ 节新增 R212 兜底路径 `/run/device-guard.status` 与 `/run/device-guard.model`，说明启动早期 `/flash` 只读时写 `/run`，日志包优先采集 `/flash`、缺失时取 `/run`。
- 第 ⑤ 节修正 dovi5 路径与用途：`/storage/dovi5.log` 是校验主日志；`/storage/dovi5-apply.log` 只记录参数应用；运行时模块为 `/storage/.dovi5/dovi5.ko`；`/storage/.config/dovi5.ko` 是用户覆盖输入；旧部署标记 `.dovi5.ko_deployed` 已废弃。
- 第 ② 节补充“升级后 Kodi 尚未启动时 kodi.log 可能仍是旧版本日志，可看文件头版本”。第 ④ 节 skip/fail 计数、第 ⑩ 节 v5.3 脚本路径与时间戳同步更新。
- 独立页 `log-paths.html` 与 `#logs` 使用同一份修订内容（页头徽标改为“beta74 镜像 · 自检 v5.3”，去掉其内嵌的重复旧内容）。

### 5. 附带修正：下载 tab

- 自检卡片 badge/说明/步骤/压缩包名/SHA 从 v5.2 同步到 v5.3（SHA `9ccc348e...9309`）。
- “四、交付与升级”表原本仍把 beta65 标成“当前”；已加入 beta74 当前 tar / img.gz 两行及 SHA，旧行改标“旧版归档”。

## 二、WB 合并与发布步骤

1. 在站点工程中合入 `docs/site/r213/index.html` 与 `docs/site/r213/log-paths.html` 的内容；保留站点生成器的 sharecode 注入、统计脚本和外链规则（本稿基于线上 HTML 修改，外链原样保留）。
2. 将站点根目录的 `dune-selftest.txt` 替换为 `packages/addons/script/dune-features/scripts/dune-selftest.sh`（v5.3，SHA256 `9ccc348e8bcad2004180de06fe54accc4c3585947c120b6ee09011066e664309`）。若要保留 `.sh` 校验，只需保证下载内容字节一致。
3. 如果 WB 同时构建 beta75 并把站点对外版本升到 beta75：
   - 同步改标题、hero、下载卡片、交付表与 release-notes 为 beta75，并写入 beta75 实际大小/SHA；不要只改页面而下载仍是 beta74；
   - `#highlights` 顶部加 beta75（R212 日志降噪与自检 v5.3）并把 beta74 标历史；`#features`/`#guide`/`#logs` 中固件版本改为 beta75、自检仍 v5.3；本稿中的 beta74 内容可直接作为 beta75 的上一版记录。
   - 若只先更新站点自检脚本和文案、未出 beta75 镜像，则保持当前 beta74 版本号即可（本稿即此状态）。
4. 发布后检查：
   - `?sharecode=...#highlights/#features/#guide/#logs` 四个锚点可切换，控制台无 JS 报错；`log-paths.html` 返回链接正常；
   - 搜索页面不再出现 `rc138` 作为当前皮肤、`v5.2`、`fa2d0ae5`、`全部 20 条`、`/storage/.kodi/temp/dovi5-apply.log` 作为校验日志、明文 `kodi/kodi` 口令；
   - 下载的 `dune-selftest.txt` 计算 SHA256 与页面一致，运行头显示 v5.3。

## 三、开发侧验证（本机只读静态检查）

- lxml 解析通过；五个 panel 齐全（download/highlights/features/guide/logs）；`#guide` 回归矩阵表体 22 行；内联 JS `node --check` 通过。
- 全页检索：`v5.2`、旧自检 SHA、`全部 20 条`、错误 `dovi5-apply.log` 校验路径、`rc138` 当前口径均清零；`#highlights` 无 `设计红线延续` 模板句；无 `kodi/kodi` 默认口令文案。
- 未在浏览器做视觉截图，未发布到 workbuddy.host；发布后由 WB 或用户确认线上页面。

## 四、WB 合入与发布回填（2026-12-22，beta75）

> 完整构建事实见 `docs/fix/BETA75_WB_BUILD_RECEIPT.md`。

- 已把 `docs/site/r213/index.html` 与 `log-paths.html` 作为站点新基底合入 `/workspace/firmware-site/`，并在此基础上升级为 beta75：标题/hero/下载链接/SHA/交付表/更新日志/功能总览/决策树/日志路径全部 beta75；#highlights 新增 beta75 段、beta74 改历史；写入 beta75 实际镜像 SHA。
- 站点 `dune-selftest.txt` 已替换为源码 v5.3（R214 后），SHA `0d839cfb...48275`，与页面标注一致（注：交接单中的 `9ccc348e...664309` 为 R212 阶段值，R214 后已变化）。
- beta75 镜像包入下载区，tar/img.gz SHA 三方一致。
- 发布一致性：`beta74`/`v5.2`/旧 selftest SHA/`fa2d0ae5`/`全部 20 条`/`设计红线延续`/明文弱口令 均清零；五个 tab 锚点齐全、sharecode 外链保留、内联 JS `node --check` 通过；rc138 仅存于 beta61 历史章节（当时皮肤升级事实）。
- `build.py` 为 R213 前旧生成器，运行会覆盖静态稿，已在文件头加「保留存档、发布前勿执行」说明；站点源以 R213 静态 HTML 为准。
- 更新日志 MD 新增 beta75 段（用户视角/去 AI 味）、beta74 归档；真机矩阵扩到 23 条（第 23 条 R212/R214）。
