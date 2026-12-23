# WB 交接：R219 beta80 构建与真机验收（DTB 日志降噪）

## 需要 WB 构建机执行

1. 基于 `coreelec-21-cpm` 最新提交（R219）构建 beta80 镜像（`DUNE_RELEASE_TAG="1.0.1R1beta80"`）。
2. 确认新的 DTB 进入镜像与升级包：
   - 仓库 `3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb` 和 `3rdparty/bootloader/dtb.img` 均已更新，大小 87362 B，sha256 `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553`；
   - 确认镜像内 `/flash/dtb.img`（或分区内 dtb）sha256 与上面一致（release 脚本从 `3rdparty/bootloader/dtb.img` 复制）；
   - 若是增量构建，注意不要沿用旧镜像缓存的 87206 B DTB。
3. 本次只改设备树，不改内核代码；无需重编 Kodi/evrepeat，但需重新打包 bootloader/DTB 区域。
4. 回传构建日志、镜像校验和与 beta80 版本号证据；本机无完整 CoreELEC 交叉构建树。

## 真机验收（Dune HD Pro Vision 4K，beta80）

| 项 | 操作 | 预期 |
|---|---|---|
| AUCPU 噪声 | 开机后 `dmesg \| grep -i aucpu` | 不再出现 `Direct firmware load for aucpu_fw.bin failed` / `load aucpu_fw.bin fail` / `load start_aucpu_fw fail`；节点存在但 disabled，不影响其它功能 |
| UART 门控 + 控制台 | 开机观察串口日志 / `dmesg \| grep 'fe07a000.serial'` | 无 `fe07a000.serial: clock gate not found`；ttyAML0 控制台仍有启动日志（未丢 console） |
| VAD 采样率 | `dmesg \| grep -i 'vad_platform_probe'` | 无 `failed to get vad wakeup sample rate`；应看到 `vad wakeup sample rate = 16000` |
| HHI/HIU 映射 | `dmesg \| grep -E 'aml_iomap.*(cbus\|error)'` | 无 `aml_iomap: read/write cbus reg ... error -1`；amvecm/vlock probe 正常完成；重点检查 HDMI 输出、HDR/DV、PQ 色彩无异常（该映射使原先失败的 HHI 寄存器读写生效） |
| 音频 effect | `dmesg \| grep -iE 'effect\|eq/drc'` | 无 `Failed to add audio effects v1 controls`；应看到 `eq/drc v1 function enable`；检查 HDMI 音频 PCM/AC3/EAC3/DTS 直通、模拟音频（T9015）输出、音量/EQ 控制正常 |
| amlvecm 属性 | `dmesg \| grep -E "Can't find  (tv_mode\|lut3d_en\|blue stretch)"` | 0 条命中；HDR/SDR 画面默认关闭 LUT3D/蓝伸缩与原行为一致 |
| 基础外设回归 | 遥控器/鼠标、USB 存储、Wi-Fi、有线网口、开关机 | 均正常，无新增 probe 失败/卡顿 |
| 自检与日志包 | 运行 `dune-selftest` v5.3 并回传日志包 | 核心项无 FAIL；请回传新的 `dmesg.txt`、`journalctl.txt`、`kodi.log`、`kodi.old.log` 以确认 15 条目标噪声消失 |

## 回退方法

- 升级前 `/flash/dtb.img` 备份或 `/storage/dtb.img.backup-*`（dtb-autoupdate 自动保留最近 3 份）；若出现 HDMI 无输出/音频异常/USB 失效，可将旧 DTB 拷回 `/flash/dtb.img` 重启。
- 若仅怀疑 `io_hiu_base`：把 `cpu_iomap/io_hiu_base/reg` 改回 `<0 0 0 0>` 重编；仅怀疑 eqdrc：删除 `auge_sound/aml-audio-card,effect` 一行重编。
- 也可以直接回退到 beta79 的 DTB（sha256 `ec3af44350c55d485c1566cacc9fd219d09b986594f87f9facbb02b7d5abffe6`），但 beta79 的 R218 Kodi/evrepeat 修复仍在；DTB 与用户态修复互不依赖。

## 已知限制与说明

- 本轮按“最小风险集合”只做 6 处改动，目标消除约 15 条内核启动日志；没有禁用 `cvbsout`、`ppmgr`、`t9015`，也没有改 TDM/ion/USB/WiFi/PCIe 节点。
- 仍会保留：T9015 DAPM route 8 条（驱动 V2 bug，需改代码）、TDM `I2SIn CLK` 重复注册、`film grain not support` 编译分支打印、`ion-dev failed get fb/secure memory`、USB port2 重试、DHD/Pcie 首轮加载失败、systemd bpf-firewall/credstore/NFS sysctl 等用户态噪声。
- 杜恩原厂 DTB 不可得（boot 加密）；本轮对照的是腾讯 4Pro 安卓原厂反编译 DTB 与 CoreELEC 上游 `mesonsc2.dtsi`/`sc2_s905x4_ah212.dts`。

## WB 构建回填（2026-12-23，beta80 合入，暂不发布）

- `3rdparty/bootloader/dtb.img` 与单板 DTB 一致，87362 B，sha256 `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553`；`bootloader/release` 已将新 DTB 复制进 release 目录，未沿用 beta75 的 87206 B 旧 DTB。`dtc` 反编译核验 R219 六处属性全部存在。
- 冒烟 R219 断言 PASS：`smoke-test-dune` PASS=443 FAIL=0 SKIP=29；`ci-local.sh` 11/11 PASS；`audit-extra-scope.sh` 的 `dtb-consistency` PASS。
- 增量编译 `release` rc=0（16m15s）、`mkimage` rc=0（1m02s）；beta80 tar `a5188a1f...f1f76`、img.gz `54987e85...bbe6`。**未发布、未推送**；真机验收仍待用户执行（见上表，重点 HDMI/HDR/DV/音频回归）。完整事实见 `docs/fix/BETA80_WB_BUILD_RECEIPT.md`。