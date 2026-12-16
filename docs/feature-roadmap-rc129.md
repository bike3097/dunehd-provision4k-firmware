# 功能总览、后续开发计划与当前优化计划（rc129）

> 目标设备：腾讯极光 4 Pro（A4111 / S905X4 / Linux 4.9.269）
> 分支：`coreelec-21-cpm`　当前最新提交：`ea5da45f53`（PPPoE 备用拨号）
> 说明：本文“已完成”仅列已提交并推送的成果；真机/交叉构建尚未执行的验证项在计划中单列。

## 1. 已开发功能清单

### 1.1 系统底层与固件适配

- [x] 完成 4 Pro 源码全量入库、DTS/DTB 源码化与打包修复，修复 clock 节点、vad_power 等内核报错。
- [x] 内置原厂 Dolby Vision blob（5.15.170-android14 版本），适配 4.9.269 内核 vermagic。
- [x] 修复普通片源（SDR/HDR10/HLG）花屏：关闭驱动默认 `hdr10_policy=0x52` 对非 DV 片源的误接管；DV 输出支持 auto/强制模式，支持开关 FEL。
- [x] 固化默认桌面 DV 策略与可回滚机制：`dovi5.conf`、`dovi5-apply`、systemd service/timer，`ENABLE=no` 一键回滚。
- [x] 修复 AUCPU 固件加载 -2 时序问题：把 `aucpu_fw.bin` 编入内核 builtin firmware。
- [x] 内核裁剪与驱动整理：清理非 4 Pro 驱动 41 包、升级博通固件、更换兼容的 WiFi 驱动。
- [x] WiFi 热重启与开机自愈：修复 `dhdpcie` 早期 probe 失败，增加开机 WiFi 自愈服务。
- [x] 启动优化：解除 Kodi 对 `network-online` 的强依赖、修复蓝牙 HCD 加载、维护任务异步 timer 化、修复 systemd 依赖环。
- [x] 品牌与身份对齐：Dune HD 开机 logo、卷标 `DUNEHD`、设备版本线与更新日志体系。
- [x] 双包交付流程：`build-dune-dual` 固化升级包 tar + 固件包 img.gz 的成对产出与校验。

### 1.2 媒体播放与音频

- [x] 音频直通按硬件能力自动切换（audio-hotplug），设备名新格式适配。
- [x] SACD ISO / DSF / DFF 解码支持（`audiodecoder.sacd` 21.0.1 预装，支持 WavPack DSD/DST 到 PCM；物理 SACD 加密盘与原生 DSD 直通受 S905X4 硬件限制）。
- [x] Kodi 官方 Omega 在线插件仓库接入（三源对齐；本地镜像适配为清华 TUNA 源）。
- [x] 插件精简与版本对齐：inputstream.adaptive、ffmpegdirect 对齐 Kodi 21 Omega，修复 FFmpeg 8 API 兼容与 clearkey 补丁。
- [x] 杜比视界/VS10/片源格式角标：海报墙四态角标（DV/HDR10/HLG/SDR）。
- [x] 播放信息面板：OPPO 203 式 MEDIA INFO 三栏、HDR/声道角标、音频友好名。
- [x] 字幕与音轨：接入 filteredmovies 正式接口（`select_subtitle` / `select_audio`），GBK/Big5 字幕编码快捷切换。
- [x] 新增 AC3 转码独立开关：`audiooutput.ac3transcode`，接入 dune-control 音频菜单。
- [x] 新增 `bypass_all` 等 Dune 可验证能力控制，修复 `vs10-engine.sh`、AIPQ 探测路径与 `am_vecm aipq_en` 移植。

### 1.3 界面、皮肤与遥控交互

- [x] bluray 皮肤重构，整体对照 OPPO UDP-203 风格：主页、海报墙、详情页、播放页、设置页。
- [x] 播放页 203 版式：起播加载页、顶部状态条、底部输出条、底部六图标栏与更多浮层。
- [x] 画质档位弹层、TinyPPI 入口、播放信息兜底 Kodi 原生页。
- [x] 主页/设置网络一键直达网络页；设置项蓝牙直达。
- [x] 设置页两栏联动、焦点高亮修复（修复群友反馈“选项选不了、方向键一操作就不见了”），并通过按键路由审计。
- [x] 全界面中英双语对齐、字体空白根因修复、全局配色统一为 OPPO 风格。
- [x] 细节修复：播放页冗余焦点提示、按钮顺序与图标去重、排序箭头、片源格式徽标。

### 1.4 系统功能、插件与移植能力

- [x] 对齐 Dune HD Pro Vision 4K 功能集：回补 IPTV（电视）、UPnP/DLNA，裁剪游戏/天气/可视化等非目标模块。
- [x] dune-control 菜单插件：装插件/程序入口、音频与系统控制、中英字符串、正确的能力降级与返回码。
- [x] dune-features 系统能力包：DV 调校、VS10、VXP 近似、AI PQ、硬件探测、设备指纹、软门禁。
- [x] AI PQ 插件：低/中/高三档、探测脚本修正、应用与恢复状态诚实返回、注册/重置流程完善（修复注册成功后再次点击提示“设备已注册”）。
- [x] Super 分区与 Android 特性扫描：逆向对比 4 Pro 与蓝光机固件，新增 `android-super.py` 特性提取器（`features` 子命令）。
- [x] 固件深度分析：分区挂载、super 读取、可移植项评估与对比报告。
- [x] PPPoE 备用宽带拨号：ppp 2.4.9 用户态包（pppd + pppoe.so + pppoe-discovery）、pppoe.service、拨号/断线/DNS 脚本、dune-control 菜单入口。

### 1.5 质量、自检与工具链

- [x] 一键真机自检脚本（多轮升级，含 WiFi 真故障判定、安全加固、日志降噪）。
- [x] 日志上传修复：pastebinit 超时/重试/stdin 临时文件，pastekodi 不再吞错误，域名纠正。
- [x] 冒烟测试 `smoke-test-dune` 持续扩充（当前 PASS=207 FAIL=0 SKIP=104；无完整构建产物时镜像层判据 SKIP）。
- [x] 建立质量门禁：`scripts/lint.sh`、ant `validate audit kdk lint`、`verify-kdk`、`skin_audit.py`、shellcheck、compileall、pyflakes。
- [x] 代码审计与清理：硬编码、死代码、死文件、未使用项，修复自研脚本若干 bug。
- [x] 官方皮肤/插件审计：KDK 3.4.0 校验、皮肤审计、AI PQ 插件与内置 sh 脚本检查修复。

## 2. 当前优化计划（近期，按优先级）

### P0：真机验收与构建闭环

- [ ] **PPPoE 真机验收**：交叉构建 aarch64 镜像，确认 `/usr/sbin/pppd`、`/usr/lib/pppd/2.4.9/pppoe.so`、`/etc/ppp/options`、`pppoe.service` 入镜像；真机验证菜单配置→连接→获取 IP→断开→DNS 恢复，并确认未配置时服务不启动。（离线已验：2.4.9 tarball SHA256、补丁 apply、native 编译 pppd/pppoe.so/pppoe-discovery 通过；真机未执行）
- [ ] **修复项回归**：真机复核 `/run/ppp` 目录创建、特殊字符账号密码、`eth0` 不存在时的错误提示。
- [ ] **AC3 转码开关真机验收**：验证菜单开关写入 `audiooutput.ac3transcode` 后播放 EAC3/AC3 生效与回退。（已核对 Kodi 21 配置项名与 mock 读写；真机播放效果未验证）
- [ ] **镜像层冒烟去 SKIP**：在具备完整构建产物的环境补齐 SKIP 判据，尤其是 `packages/network/ppp/package.mk` 的 aarch64 交叉编译验证。

### P1：已移植能力的可验证性与准确率

- [ ] **Dune/4 Pro 移植项真机复测**：逐项验证 `bypass_all`、`vs10-engine.sh`、AIPQ `am_vecm aipq_en` 在真机节点上的实际行为和回滚路径。
- [ ] **AI PQ 探测准确率评估**：对照真机节点与日志建立样本集，统计探测成功率/误报率，输出基准报告并修正脚本。（已完成 6 场景 fixture 基准 6/6=100%，并修复“仅策略可写”被误判为只读的缺陷；真机样本仍待补）
- [ ] **固件新版本跟踪**：备份并分析后续升级固件，继续对比 4 Pro 与蓝光机分区，评估新增可移植特性。
- [x] **Super/Android 特性清单闭环**：把 `android-super.py features` 扫描结果逐项标注“已移植/可移植/不可移植/仅记录”，给出证据与验收条件。（见 `docs/feature-closure-matrix-rc129.md`；真机 `features` 运行记录待补）

### P2：体验优化与长期维护

- [ ] **UI 交互全链路回归**：遥控器上下左右/确认/返回/信息键覆盖主页、海报墙、详情页、播放页、设置页、各弹窗；复测焦点高亮与颜色一致性。（已新增 `skin_audit.py focus` 静态门禁，189 个焦点目标 0 失败；真机遥控回归待做）
- [ ] **播放页细节打磨**：对照 OPPO 203 真机截图复查剩余布局/动画/文案差异，保持不破坏 Kodi 21.3 兼容。
- [ ] **偏航项清理**：继续清理残留硬编码、死代码、未使用资源；为新增脚本补充 smoke 断言。
- [x] **版本与文档同步**：统一更新日志、发布说明、版本线和报告文档；发布前跑两轮全家桶并保留日志。（本轮文档与报告已同步；版本号按约束不改）
- [ ] **长期兼容**：跟踪 Kodi 21.x/CoreELEC 上游安全与驱动更新，评估 Kodi 22 升级成本，避免破坏现有 OPPO 皮肤与插件接口。

## 3. 后续开发计划（中期候选池，评估后立项）

| 方向 | 候选内容 | 前置条件 / 风险 | 建议优先级 |
| --- | --- | --- | --- |
| 固件逆向移植 | 继续深挖 4 Pro / 蓝光机新固件的 super、系统属性、服务与节点差异 | 需要真机固件备份与可回滚验证；不可移植项只做记录 | 高 |
| 媒体能力 | 评估更多 Kodi 21 媒体插件与格式支持（如剩余音频/字幕/串流能力） | 受 S905X4 硬件与内核 4.9 驱动边界约束 | 中 |
| 网络能力 | PPPoE 真机稳定后的连接状态/重连/日志增强，其他备用联网方式评估 | 需先完成 P0 真机验收 | 中 |
| 皮肤体验 | OPPO 203 更多页面一致性、动效与可访问性优化 | 需保持 KDK 0 error、0 warning 与 Kodi 21.3 兼容 | 中 |
| 工程质量 | 构建机/CI 化跑全家桶与冒烟，形成发布门禁 | 依赖完整构建环境与镜像产物 | 中 |
| 性能优化 | 启动耗时、内存占用、解码/网络瓶颈基线化与优化 | 先采集真机基线数据，避免无依据优化 | 低 |
| 插件能力 | AI PQ 插件其余功能完善与兼容性扩展 | 先完成探测准确率评估与真机验证 | 中 |

## 4. 风险与边界

- 未在真机执行的项（PPPoE 实际拨号、aarch64 交叉构建、真机节点行为）不得标记为已验证；报告与更新日志需如实区分“本机通过”和“待真机确认”。
- 内核 4.9 与 S905X4 硬件限制客观存在（如原生 DSD/DoP 直通、物理 SACD 加密盘），对外描述保持能力边界。
- 所有系统级新功能默认不改变现有有线/无线网络策略，保留开关、回滚路径与未配置时的无副作用行为。