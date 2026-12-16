# 中期候选池评估、前置条件与风险边界（rc129）

> 依据：`docs/feature-roadmap-rc129.md` 第 3 节 + 真实离线固件树（Dune r24、腾讯 4 Pro 2021）+ 当前 `coreelec-21-cpm` 代码与 `linux.aarch64.conf`。
> 原则：能离线落地且有明确收益的先落地；依赖真机/完整构建的先立项评估，不伪造验证结果。

## 1. 本轮落地结论摘要

| 方向 | 本轮动作 | 结论 |
| --- | --- | --- |
| 固件逆向移植 | 重扫 Dune/4 Pro 固件库与可执行文件差异，核对内核 PPP 配置 | 输出候选判定矩阵；近期不新增高风险移植 |
| 媒体能力 | 核对既有能力与硬件/内核边界 | 维持现状，第三方插件需真机兼容性门禁后立项 |
| 网络能力 | 复核 PPP/PPPoE/PPTP/L2TP 内核配置与固件插件 | PPPoE 已做；PPTP/L2TP 缺内核模块，列为条件候选 |
| 皮肤体验 | 保留已加入的 `skin_audit focus` 静态门禁 | 下一步需真机遥控/截图对照，静态阶段完成 |
| CI 门禁 | 新增 `scripts/ci-local.sh` 本地发布门禁 | 本机可一键跑 lint/AI PQ/皮肤审计/aarch64 ASan/冒烟测试/ant；待接构建机 |
| 性能基线 | 新增 `scripts/perf-baseline.sh` 只读采集脚本 | 工具就绪，需真机采样形成基线后再谈优化 |
| AI PQ 扩展 | 新增 off 还原/幂等 3 个基准，修复无 `pq_base` 时 off 不还原的问题 | fixture 9/9 = 100% |

## 2. 逐方向评估

### 2.1 固件逆向移植

真实固件重扫发现的可评估差异：

| 候选 | 固件证据 | 当前 CoreELEC 4.9 状态 | 判定 | 前置条件 / 风险边界 |
| --- | --- | --- | --- | --- |
| PPPoE | 4 Pro 固件有 `pppd`、`libpppoe.so`、`pppoe_wrapper`、`ro.vendor.platform.has.pppoe=true`；Dune 无该属性 | **已移植**：`packages/network/ppp`（pppd 2.4.9）+ `pppoe.service` + 菜单 | 已落地，待交叉构建/真机 | 真机拨号/断开/DNS 恢复；未配置无副作用 |
| PPTP / L2TP 备用拨号 | 两套固件均有 `pppopptp-android.so`、`pppol2tp-android.so` | 内核 `CONFIG_PPP_MPPE=m` 存在，但 `CONFIG_PPTP`、`CONFIG_PPPOL2TP` 未启用；当前 ppp 包为省 openssl 关闭 `CHAPMS/MPPE` | **条件候选（待立项）** | 需先启用内核模块并重编 pppd（openssl/MPPE）；涉及认证安全与内核改动，必须先真机回滚验证，优先级低于 P0 |
| 字幕下载/服务 | Dune 有 `download_subtitle`、`subtitleserver`、`libSubtitleClient.so`；4 Pro 也有 `subtitleserver`、`libSubtitleClient.so` | Kodi 21 有自有字幕体系；皮肤已有 GBK/Big5 编码切换 | **观察/候选** | 需确认 Kodi 现有字幕下载插件是否满足；移植 Android 服务需网络 API 与安全评估，不能直接搬运闭源库 |
| `dune_mediainfo` | Dune 专有媒体信息工具/库 | Kodi 已有 MediaInfo 与 OPPO 信息页 | **仅记录，不移植** | 避免重复造轮子与闭源依赖 |
| 内置 VFD（TM1628） | Dune 有 `vfd` 能力；4 Pro 无 | 无 `tm1628` 内核驱动；`ess-hw-detect.sh` 仅探测外接 USB VFD | **有条件（仅外接 USB 已有）** | 内置 VFD 需内核驱动与硬件验证，不伪造 UI |
| HDR10 TMO | Dune 固件有 Android 5.4 `hdr10_tmo_alg.ko` | 4.9 内核 ABI 不兼容 | **不可移植** | 不强行 insmod，仅记录扫描证据 |
| AI PQ HAL | 两套固件均有 `libpqcontrol.so` HAL 符号 | `aipq-engine.sh` 已映射 4.9-20 节点并通过 9 项 fixture | **已移植（软件映射），本轮扩展 off 还原** | 真机节点权限/画面效果仍需验收；无节点诚实报不可用 |
| Miracast/HDCP2、AISR/sharp、OMX2、Vulkan | Dune/4 Pro 差异见闭环矩阵 | 4.9 无对应栈/节点 | **不可移植/仅记录** | 不立项 |

**下一步动作**：以 `docs/feature-closure-matrix-rc129.md` 为索引，真机补 `android-super.py features` JSON 基线；PPTP/L2TP 仅在完成内核配置评估、真机回滚方案和 P0 PPPoE 验收后再立项。

### 2.2 媒体能力

- 已有能力：SACD ISO/DSF/DFF 解码（受物理 SACD/原生 DSD 直通硬件边界限制）、DV/HDR10/HLG 处理、DTS/Dolby 音频直通策略、filteredmovies 字幕/音轨接口、AC3 转码开关。
- 评估结论：当前 Kodi 21.3 插件栈已对齐；新增第三方媒体插件/解码扩展统一采用**真机兼容性门禁**：先确认 4 Pro 硬件能力与 4.9 驱动，再验证播放稳定性，禁止仅凭 Android 固件存在同名库就宣称可移植。
- 风险边界：受 S905X4 与 Linux 4.9 限制；不做无硬件依据的格式承诺。

### 2.3 网络能力

- PPPoE 已实现，当前等待真机/交叉构建 P0 验收。
- PPTP/L2TP：固件有 Android 插件，但 4.9 内核配置未开 `CONFIG_PPTP`/`CONFIG_PPPOL2TP`；属于**条件候选**，前置条件是内核模块配置、pppd 重新启用 MPPE/openssl、安全与回滚验证。
- 其他联网方式（如 WireGuard）：内核只有 `CONFIG_TUN=m`，未见 WireGuard 配置；不纳入当前计划，避免扩大攻击面。

### 2.4 皮肤体验

- 已完成静态门禁：`skin_audit.py focus` 校验 80 个 XML 的 189 个焦点目标，0 失败；KDK errors=0 warnings=0。
- 待真机：遥控器上下左右/确认/返回/信息键覆盖主页、海报墙、详情页、播放页、设置页、弹窗；对照 OPPO 203 截图复查布局/文案/颜色一致性。
- 风险边界：不得破坏 Kodi 21.3 控件语义与 KDK 零错误；无真机回归前不做大范围动画/布局改动。

### 2.5 CI 门禁

- 已新增 `scripts/ci-local.sh`：一次执行 `lint.sh -v`、AI PQ 基准、`skin_audit.py`、`asan-aarch64.sh`、`smoke-test-dune`，并在检测到 ant/JDK11 时执行屏幕/皮肤 ant 校验；日志落在 `CI_LOG_DIR`。
- 前置条件：CI 镜像需装 openjdk-11、ant、aarch64 交叉 gcc、qemu-user；镜像层（release 构建产物）断言需要另备完整构建机。
- 风险边界：本地 CI 只覆盖静态/单测/mock 层，不能替代真机验收与镜像构建；aarch64 ASan 工具链缺失时返回 SKIP（不伪装 PASS）。

### 2.6 性能基线

- 已新增 `scripts/perf-baseline.sh`（只读，不改系统）：采集内核、uptime、loadavg、内存、Kodi PID/RSS、`/flash/boot-trace` 里程碑摘要、温度、systemd 失败单元、Kodi 日志错误数、`/storage` 占用。
- 真机采样计划：同版本固件连续 3 次冷启动取 M1/M2/M3 中位数；固定片源播放 30 分钟记录 RSS/温度/错误数；优化前后用同脚本同条件对比。
- 风险边界：未拿到真机基线前不做“无依据优化”；任何调优需单独提交并可回滚。

### 2.7 AI PQ 扩展

- 本轮扩展基准到 **9 个场景**：新增 `middle -> off` 全量还原、`pq_default` 回退还原、无 `pq_base` 时旧缩放值 off 回退内核默认表；修复 `apply_preset off` 在无基准文件时可能不写回默认表的问题。
- 基准结果：9/9 = 100%（fixture）。
- 前置条件/风险：4 Pro 真机节点实际权限、写行为与画面观感仍需真机验收；fixture 通过不等于真机效果通过。

## 3. 立项优先级（更新）

1. **P0（先做）**：PPPoE/AC3 真机与 aarch64 交叉构建验收、真机 `android-super.py features` 基线、AI PQ 真机样本。
2. **P1（随后）**：皮肤遥控器全链路真机回归；CI 镜像接入 `scripts/ci-local.sh`；真机执行 `perf-baseline.sh` 建立性能基线。
3. **P2（条件立项）**：PPTP/L2TP（先补内核配置与 pppd MPPE）；字幕下载/其他媒体插件（先做真机兼容性评估）；皮肤动效优化（先过真机回归）。
4. **不立项**：HDR10 TMO、Miracast HDCP2、AISR/sharp、dune_mediainfo 闭源搬运；仅保留扫描记录。

## 4. 本轮变更

- 修改 `packages/addons/script/dune-features/scripts/aipq-engine.sh`：off 无 `pq_base` 时回退内核默认表，避免残留缩放值。
- 修改 `scripts/audit-aipq-probe.py`：新增 3 个 off 还原/幂等场景，基准扩至 9 项。
- 新增 `scripts/ci-local.sh`：本地 CI 发布门禁。
- 新增 `scripts/perf-baseline.sh`：真机性能基线只读采集。
- 修改 `scripts/lint-scope.txt`：登记两个新脚本。
- 新增 `docs/midterm-candidates-assessment-rc129.md`：本评估文档。
## 5. 本轮验证结果

- `bash scripts/lint.sh -v`：FAIL=0 SKIP=1（Python/Shell/C 其他项与 KDK 通过；当前 VM 会话缺少 aarch64 交叉工具链，aarch64 ASan 如实 SKIP，上一轮安装工具链后曾实测 PASS 8/8 参数）。
- `python3 scripts/audit-aipq-probe.py`：**9/9 = 100%（fixture）**。
- `bash scripts/ci-local.sh`：lint / aipq-bench / skin-audit / smoke / ant 全部 PASS；asan-aarch64 为 SKIP（依赖缺失），汇总 FAIL=0 SKIP=1。
- `bash scripts/smoke-test-dune`：`PASS=208 FAIL=0 SKIP=104`。
- `sh scripts/perf-baseline.sh`：在无真机节点的 VM 上可正常输出 NA 字段，不报错。
- 真机/构建环境相关项（PPPoE 真机、aarch64 交叉构建、真机性能采样、真机 UI 遥控回归）保持待办，未标记已验证。
