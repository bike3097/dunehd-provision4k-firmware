# dune-selftest 真机检测扩展方案（v4.0）

## 背景

`packages/addons/script/dune-features/scripts/dune-selftest.sh` 现有 18 节只读自检，已覆盖系统身份、启动卷标、有线/WiFi/蓝牙、声卡、GPU、DV/FEL、Web/SSH、Kodi/皮肤/插件、AI PQ 静态定义、音频策略、boot-trace、驱动残留、dmesg、MTU、FEL 人工模板与日志打包。

但近几轮新增功能（PPPoE 备用拨号、AC3 转码开关、字幕编码设置、AI PQ 引擎节点探测、VS10/DV 输出状态、dune-features 脚本与服务、系统健康与网络运行态）尚未纳入真机核验，导致真机测试不全面。

## 约束

- 只读：不写系统配置、不重启服务、不拨号、不改 sysfs。
- 不打印敏感信息：PPPoE 配置只检查字段是否存在/非空，绝不输出密码。
- POSIX sh / CoreELEC busybox ash 兼容；无 `local`、无 `eval`、无数组。
- 支持 `--sysroot` 离线 mock，系统级命令（systemctl/ps/df/ip route 等）仅在真机模式运行。
- 输出写入白名单保持 `/storage`、`/tmp`、`/flash` 绝对路径；脚本自身版本递增为 `4.0`。

## 新增检测章节

- [x] 18. 自研功能脚本与 systemd 单元完整性：核对 dune-features 脚本、dovi5 执行脚本、systemd 单元、失败单元（真机）。
- [x] 19. PPPoE 备用拨号只读核验：pppd/插件/拨号脚本/配置字段/启用状态/接口存在性，密码只判非空不输出。
- [x] 20. dune-control 增强设置核验：AC3 转码开关、字幕编码设置、插件版本与 dune-control 日志状态。
- [x] 21. AI PQ 真机节点与引擎探测：5+1 个 sysfs 节点、权限/可读值、持久化档位、调用 aipq-engine.sh --probe 的结果汇总。
- [x] 22. DV / VS10 / 显示输出状态：dovi5.conf 关键项、dovi5 模块/脚本、显示模式、dv_cap/hdr_cap、vs10-engine.sh --probe 的 SINK 能力行。
- [x] 23. 网络运行态只读核验：eth0/wlan0 IPv4、默认路由、DNS 配置、PPP 接口状态（仅真机读运行态）。
- [x] 24. 系统健康快照：温度、内存可用率、存储占用（真机）、负载、Kodi 进程与崩溃日志、失败 systemd 单元。
- [x] 25. 日志打包章节顺延编号，并补充新功能相关只读日志（不含 PPPoE 密码文件）。

## 验证

- [x] `sh -n` / `busybox` shellcheck（`scripts/lint.sh -v`）通过。
- [x] 构造 `--sysroot` mock 根目录验证新增章节输出与原有章节不回归。
- [x] 运行冒烟测试 `bash scripts/smoke-test-dune` 通过。
- [x] 提交并推送。
## 验证结果

- 脚本版本：`SELFTEST_VER=4.0`；新增第 18-24 节，日志打包顺延第 25 节。
- 离线 mock 实测：新增 7 节全部正常输出，AI PQ 节点 5/5、aipq/vs10 引擎探测正常，dovi5.conf 解析正确，PPPoE 密码未出现在报告中；`PASS=38 WARN=10 FAIL=1`（FAIL 为 mock 环境使用宿主 dmesg 导致，非脚本新逻辑）。
- 真机待验证项：systemctl failed 单元、实际 IPv4/默认路由/存储占用/Kodi 进程需在真机运行确认。
- 全量门禁：lint `FAIL=0 SKIP=1`（仅缺交叉工具链项）；ant `validate audit kdk lint` BUILD SUCCESSFUL；verify-kdk errors=0 warnings=0；skin_audit focus 189 项失败 0；AI PQ 基准 9/9=100%；冒烟 `PASS=208 FAIL=0 SKIP=104`。

## v4.0 复查：Bug 与 Shell 全家桶修复（2026-12-16）

- [x] 修正日志打包 `skin-selfheal.log` 路径错误（实际为 `/storage/.kodi/temp/skin-selfheal.log`，非 `log/` 子目录），并补采 `.old`。
- [x] 修正 `--sysroot` mock 模式默认仍写宿主 `/storage` 的问题：mock 默认报告与日志包落 `/tmp`，真机行为不变。
- [x] 修正 mock 模式 `cmd_out` 读取宿主 `dmesg/lsmod/blkid/ipaddr/uname` 造成污染与假 FAIL：mock 改读 `${SYSROOT}/proc/*`，并跳过 mock 下 `ip route` 与在线 curl 探测。
- [x] 修正 8080 自检日志关键字写死 8080：改为使用动态 `WS_PORT`，避免自定义端口时误报。
- [x] 修正 PPPoE 配置权限校验：兼容 BusyBox `stat` 可能输出的 `0600/0400`。
- [x] 修正 `gs_value` XML 匹配：使用 `grep -F` 精确匹配 id，避免 `.` 通配误匹配。
- [x] 修正温度节点数字校验：严格校验整数，避免异常内容触发 `[ -gt ]` 报错。
- [x] 修正 AI PQ `pq_data` 只写节点在不可读时显示 `<empty>` 不准确的问题，显示 `<write-only>`。
- [x] sh 全家桶：`sh -n` / `dash -n` / `bash -n` / `shellcheck -s busybox -S style` / `shellcheck -s dash -S warning` 全部 0 问题。
- [x] mock 复测：`PASS=42 WARN=8 FAIL=0`（干净 mock）；注入 `Kernel panic` 时正确 `FAIL=1`；PPPoE 密码未出现在报告。
- [x] 全量门禁：`scripts/lint.sh` FAIL=0 SKIP=1；冒烟 `PASS=208 FAIL=0 SKIP=104`。
