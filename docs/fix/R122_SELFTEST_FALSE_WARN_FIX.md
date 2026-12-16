# R122 自检脚本误报修复与 super 只读核验

## 问题澄清：最新自检脚本与 super features 崩溃无关

- [x] 核对用户上传的 `dune-selftest.txt` 与仓库 `packages/addons/script/dune-features/scripts/dune-selftest.sh`：逐字节一致（v4.0，71477 字节）。
- [x] 当前 v4.0 自检脚本**没有调用** `/usr/lib/libreelec/android-super.py features`，只检查旧插件 `script.dune-features` 是否存在。
  因此运行最新自检脚本不会触发 super 多段挂载 `LOOP_SET_STATUS64 EBUSY`，也无法覆盖该缺陷。
- [x] 该崩溃是检查期间手工执行 `python3 /usr/lib/libreelec/android-super.py features` 时暴露的；
  真机 `/usr/lib/libreelec/android-super.py` 仍是旧版（48973 字节），R120 修复版只在 `/tmp` 验证，尚未进入该机固件。
  R120 修复已提交在 `7642d26cbf`，等增量编译刷入即可。

## 真机最新自检报告核查（2026-12-16 20:30，beta54）

- [x] 总体结果：`PASS=49 WARN=5 FAIL=0`。逐项复核 5 条 WARN：

| 警告项 | 复核结论 | 处理 |
|---|---|---|
| hci0 存在 | 真实告警：`brcmfmac_sdio-firmware-aml.service` 执行 `hciattach /dev/ttyS1 bcm43xx` 报 `Failed to reset chip`，导致 hci0 未出现 | 保留告警，需另查蓝牙硬件/固件链路 |
| systemd failed 单元 | 确实有失败单元，但脚本 `awk 'NF>1{print $1}'` 只取到状态符 `●` | 修复为提取行内真实单元名，正确显示 `brcmfmac_sdio-firmware-aml.service` |
| FEL 前置·校验状态 | 误报：`/storage/dovi5.log` 缺失，但 `dovi5.ko`、`/storage/.dovi5/state` 与已加载模块都在 | 满足三者齐全时降为 INFO，仍保留真正的缺模块/缺 state 告警 |
| Kodi 崩溃日志 | 误报：现有 `kodi_crashlog_20261214225416.log` 是 12-14 旧日志，早于本次启动 | 比较 mtime 与 `/proc/stat btime`，早于本次启动降为 INFO |
| 未知内核 error（vout） | 2 行 `vout: error: no matched vout mode, exit` 为启动/HPD 显示模式探测噪声，当前显示 1080p60 正常 | 精确加入 KNOWN_NOISE 白名单 |

- [x] 观察项（非告警）：WiFi 配置层 `ccode=CN`，运行时 regdom 读回 `00`，当前联网正常，后续可单独核对 regulatory。

## 脚本修复内容

- [x] `FAILED_UNITS` 提取首个 `*.service/*.socket/*.mount/...` 单元名，不再输出只有 `●`。
- [x] `dovi5.log` 缺失时，若 `dovi5.ko` + `state` + 已加载模块三者齐全，记 INFO 并说明非故障。
- [x] Kodi 崩溃日志增加 mtime 与本次启动 `btime` 比较，历史崩溃降为 INFO，本次启动崩溃仍 WARN。
- [x] `vout: error: no matched vout mode, exit` 加入已知启动探测噪声白名单。
- [x] 新增“20b. super 动态分区只读核验”：仅调用 `android-super.py info`，不挂 loop、不导出镜像，避免自检触发旧版 features 缺陷。
- [x] 同步增加 smoke-test 4 条回归断言。

## 真机复测（修复版脚本上传 `/tmp` 运行，未覆盖系统文件）

- [x] `sh /tmp/dune-selftest-r122.sh --no-bundle --out /tmp/selftest-r122.txt`：`RC=0`。
- [x] 结果由 `PASS=49 WARN=5 FAIL=0` 改善为 `PASS=51 WARN=2 FAIL=0`。
- [x] 剩余 2 条 WARN 为同一蓝牙根因：`hci0 存在` 与 `systemd failed 单元 :: brcmfmac_sdio-firmware-aml.service`。
- [x] super 只读核验：`PASS super 动态分区 :: slot0（请求=-，依据=first-valid）；逻辑分区 5 个（只读 info）`。
- [x] FEL 校验状态、Kodi 历史崩溃、vout 噪声均按预期降为 INFO / PASS。

## 云端检测

- [x] `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`
- [x] `bash scripts/smoke-test-dune`：`PASS=212 FAIL=0 SKIP=104`

