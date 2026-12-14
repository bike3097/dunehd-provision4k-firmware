# 文档索引（docs/）

本表回答一个问题：**哪份报告还在说真话，哪份已被后续版本取代**。按"这份报告在回答什么问题"分五类，不按日期、不按作者。

- 对应版本填 R 号（内部构建序号）或 beta 号；对外统一版本见根目录 `CHANGELOG.md` 与 `README.md`。
- "仍有效=部分"表示结论主体成立、但个别条目已被后续修复覆盖，看"备注"列。
- 对外逐版发布亮点（beta6–beta15）以工作区 `DuneHD-ProVision4K-更新日志.md` 为准；本仓库只留技术报告。

## build/ — 怎么编出来、编出来对不对

| 文件名 | 一句话结论 | 对应版本 | 仍有效 | 备注 |
|---|---|---|---|---|
| CORELEC_BUILD.md | CoreELEC 定制系统构建方案 | R1–R5 | ✅ | 构建框架说明 |
| MIRROR_AND_COMPILE.md | 依赖源换国内镜像 + 全量编译一致性核对 | R5 | ✅ | TUNA/ghfast.top 口径 |
| DEPLOY.md | U 盘/SSH 部署指南 | R1 | ✅ | 部署操作手册 |
| NG_MIGRATION.md | 迁 CoreELEC-NG 4.9、dovi.ko 取证与迁移方案 | R6 | ✅ | 迁移决策依据 |
| NG213_FINAL_BUILD_REPORT.md | NG 21.3 / avdvplus R10 全量编译报告 | R10 | ✅ | 编译基线记录 |
| NG213_PLUGIN_PURGE_AND_BUILD_REPORT.md | NG21.3 插件清理 + 全家桶审计 + 编译 | R10 | ✅ | |
| NG_DRIVER_SLIST.md | NG 4.9 驱动白名单与功能裁剪 | R10 | ✅ | |
| CODE_FULLCHECK.md | cppcheck/clang-tidy/ASan 全家桶检查与修复 | R15 | ✅ | |
| FINAL_CONSISTENCY_REPORT.md | 源码 ↔ Dune 蓝光机最终一致性核对 | R10 | 部分 | "最终"是历史命名；结论以 R10 为准 |
| THIRD_PARTY_PRUNE.md | Phase F 第三方依赖库源码裁剪 | R9 | ✅ | |
| DRIVER_SOURCE_PRUNE.md | Phase E 驱动源码物理移除 | R9 | ✅ | |
| FEATURE_TRIM_VALIDATION.md | 功能裁剪校验总表（原厂 ↔ 当前） | R10 | ✅ | |
| UPSTREAM_SYNC_VERIFY_20261207.md | bxy007/CoreELEC 上游同步核验 | 2026-12-07 | ✅ | X10.6 吸收核对 |

## reverse/ — 原厂干了什么、我们差在哪

| 文件名 | 一句话结论 | 对应版本 | 仍有效 | 备注 |
|---|---|---|---|---|
| REVERSE_4PRO_FEATURE_ADJUDICATION.md | 4Pro 逆向 × 待验功能裁决 | R1 | ✅ | |
| REVERSE_4PRO_LAYERED_EVIDENCE.md | 4Pro 固件分层取证（修正版） | R1 | ✅ | |
| FIRMWARE_COMPARISON.md | Dune HD Pro Vision 4K vs 极光 4Pro 固件对比 | R1 | ✅ | |
| FUNCTION_COMPARISON.md | 原厂固件 vs 当前功能对比 | R1 | ✅ | |
| FUNCTION_GAP_ANALYSIS.md | 功能差距审计（当前 ↔ Dune HD Pro） | R1 | ✅ | |
| OTHER_FUNCTIONS.md | 其他功能架构与精简设计 | R1 | ✅ | |
| UNDEV_FEATURES_ARCHITECTURE.md | 未开发功能补齐架构设计 | R1 | ✅ | 设计稿，非实现 |
| VS10_ENGINE.md | VS10 引擎移植与转换决策架构 | R2 | ✅ | 首选路径后于 beta1 改 amdolby_vision |
| DOVI_KO_OPTIMIZATION_REPORT.md | dovi.ko/dovi5.ko 逆向裁决与优化 | R2 | ✅ | 5.15 blob 口径基线 |
| REAL_KEYDB_INTEGRATION_REPORT.md | 真实 AACS KEYDB 密钥库整合 | R2 | ✅ | 63.7MB/190846 条 |
| COMMUNITY_DTB.md | 社区 DTB 取证与部署 | R6 | ✅ | |
| DTS_ANALYSIS.md | DTS 引导 CoreELEC、DTS 对齐 | R6 | ✅ | |
| SKIN_REMOTE_FUNCTIONS.md | 皮肤遥控器交互功能开发 | R1 | 部分 | 皮肤已换 Estuary MOD V2 Omega（R10） |
| BXY_CORELEC_X10_ANALYSIS_AND_PORT_REPORT.md | bxy007/CoreELEC X10.x 深度分析与移植 | R6 | ✅ | |
| FORBXY_P0P1_ANALYSIS_REPORT.md | forbxy 源码线 P0/P1 深度分析 | R6 | ✅ | |

## fix/ — 修了什么问题、怎么验的

| 文件名 | 一句话结论 | 对应版本 | 仍有效 | 备注 |
|---|---|---|---|---|
| R66_LOG_TRIAGE.md | 1213 日志包全量汇总：39 行内核噪声逐类判定 + 13 项非内核问题的处置状态 | R66 | ✅ | 自检噪声白名单同源 |
| R65_WIFI_WARM_REBOOT.md | WiFi 软重启不启用：WL_REG_ON 未被拉低，DTB 补供电脚 + 自愈四级复位阶梯 | R65 | ✅ | 判据 `gpio_wl_reg_on=56`（非 -1） |
| R64_CN_UX_DEFAULTS.md | 国内操作习惯默认值适配（24h/按键音/蓝光C区/遥控延迟）+ 存量一次性迁移 | R64 | ✅ | 迁移标记 `.cn-defaults-r64-applied` |
| R67_WIFI_WARM_REBOOT_FIX.md | DTB 编译暴露 R65 label 错误；改用 /dev/wifi_power ioctl 硬复位 | R67 | ✅ | 取代 R65 的 DTB 结论 |
| R68_DTB_AUDIT_AND_AUCPU.md | DTB 0 错误/告警全为风格；aucpu -2 因固件 4.3s 才就位，已改 is not set 关闭 | R68 | ✅ | 含内核配置改动 |
| R69_SUPER_PARTITION_READER.md | NG 只读解析 super(LP)：列逻辑分区/单段 ext4 只读挂载/多段导出 | R69 | ✅ | 仅 Amlogic-ng |
| R70_DTB_WARNING_QUIET.md | 96 条 dtc 告警=风格项，内核本就默认关；独立脚本补齐同口径后 0 告警 0 错误，DTB 逐字节不变 | R70 | ✅ | 只改 compile_dtb.sh |
| R71_LINT_AND_TESTS.md | Python/Shell 全家桶全绿；修 5 处（编码/静默失败/SC2086/SC2015/宽异常），AST 哈希证明 black 重排零语义变化 | R71 | ✅ | 新增 scripts/lint.sh |
| R72_CN_LANGUAGE_DEFAULT.md | 出厂默认简中界面 + modv2 自带 NotoSansCJKsc 字库；存量迁移只改 default="true" 的项，不覆盖用户手选 | R72 | ✅ | 含 unknownsources 取舍说明 |
| R74_NETPATH_MEASUREMENT.md | 实机链路实测：QMediaSync 302 0.6s + 115 CDN TTFB 0.3s；带宽 13.7MB/s 够用，瓶颈是约 50 次×0.3s 的 UDF 往返（=16s） | R74 | ✅ | 账号/签名已隐去 |
| R73_CACHE_OFF_AND_STRM_PROBE.md | 关 Kodi 播放缓存（FastVFS 自带缓冲，两层串联）；strm302+ISO 本就支持，慢在 UDF 枚举；新增逐跳计时探针 | R73 | ✅ | FastVFS 源码不在本仓库 |
| R20_网卡驱动核验与清理升级报告.md | R20 网卡驱动核验、残留清理与升级 | R20 | ✅ | |
| R21-WiFi与Skin修复报告.md | R21 真机 WiFi 驱动恢复 + Skin 修复 | R21 | 部分 | WiFi 方案后于 R55 治本替换 |
| BOOT_DESKTOP_FIX_REPORT.md | 进桌面故障定位与修复（第一轮） | R3 | ❌ 已被取代 | 结论由 R59/R24 覆盖 |
| BOOT_DESKTOP_FIX_REPORT_R2.md | 进桌面故障定位与修复（第二轮 R23） | R23 | 部分 | 根因后于 R24 补齐节点重定位 |
| BOOT_LOGO_FIX_REPORT_R4.md | 开机画面（splash/皮肤）问题定位 | R4 | ✅ | |
| BOOT_MINOR_ISSUES_REPORT.md | 启动日志次要问题定位（R14） | R14 | ✅ | |
| BRAND_MENU_RESTORE.md | 品牌改名与菜单 1:1 还原 | R3 | ✅ | DuneHD 品牌基线 |
| 桌面花屏与汉化-深度诊断报告.md | 桌面花屏 + 汉化 + 自加功能显示诊断 | R30–R32 | 部分 | "深度"是历史命名；花屏根因见 R30/R31 |
| SKIN_ANT_PY_AUDIT.md | 皮肤 Ant/kdk + Python 全家桶审计闭环 | R10 | ✅ | |
| SKIN_P5_GAP_CLOSURE.md | 皮肤功能 vs Dune 逆向 P5 差距闭环 | R10 | ✅ | |
| P0_INTEGRATION_AND_DRIVER_UPGRADE_REPORT.md | P0 集成 + 驱动升级 + 蓝牙导入 | R9 | ✅ | |

## decision/ — 为什么这么定、哪些坑走不通

| 文件名 | 一句话结论 | 对应版本 | 仍有效 | 备注 |
|---|---|---|---|---|
| BLURAY_COREELEC_DEV.md | 极光 4Pro 精简蓝光机开发文档 | R1 | ✅ | 总纲 |
| BOUNDARY_RESOLUTION.md | 已知边界处置报告 | R1 | ✅ | 闭源/硬件边界 |
| DEVELOPMENT_PLAN.md | 精简蓝光固件开发计划 | R1 | ✅ | |
| HISTORY_RESIDUE_CLEANUP.md | Phase G 历史残留清理 | R9 | ✅ | |
| GITEE_PUSH_STATUS.md | Gitee 推送状态记录 | R60 | 部分 | 强推后 SHA 已变，以当前远端为准 |

## reference/ — 查资料用

| 文件名 | 一句话结论 | 对应版本 | 仍有效 | 备注 |
|---|---|---|---|---|
| REAL_HW_INFO.md | 极光 4Pro A4111 真实硬件信息 | — | ✅ | 硬件速查 |
| REMOTE_CONTROL_8080_GUIDE.md | 8080 远程控制通道说明 | R58 | 部分 | 8080 已改默认关闭+需认证，本文件讲通道原理仍有效 |

> 命名规范（今后新报告）：修复类 `R<编号>_<主题>_<YYYYMMDD>.md`；一次性分析 `<主题>_<YYYYMMDD>.md`；长期手册 `<主题>.md`。禁用"最终/深度/全面/完整版/V2"等词——版本靠日期，不靠序号。存量报告里的这类词是历史命名，保留原名以免断链，新报告不再使用。
