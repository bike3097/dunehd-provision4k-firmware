# R268 beta112 启动循环恢复 WB 构建交接

- 目标版本：建议 `1.0.1R1beta113`（在 beta112 基础上只回退 ALSA 用户态 + 前移 boot-trace 取证）
- 分支：`coreelec-21-cpm`
- 相关提交：R268 修复提交（本文件同提交）
- 影响范围：
  - `alsa-lib` / `alsa-utils` 回退到 1.2.11（等价 revert `049bd26bbe`），恢复旧 topology 补丁；
  - `boot-trace.sh` 先抓 pstore/早期 dmesg 再写 header/sync；
  - 内核 4.9.269、Image.lzo、DTB、`dhdpci.ko`、Kodi 均不变。

## 1. 构建前核对

1. 拉取 `coreelec-21-cpm` 最新提交，确认：
   - `packages/audio/alsa-lib/package.mk` 为 `1.2.11`，SHA256 `9f3f2f69b995f9ad37359072fbc69a3a88bfba081fc83e9be30e14662795bb4d`；
   - `packages/audio/alsa-utils/package.mk` 为 `1.2.11`，SHA256 `9ac6ca3a883f151e568dcf979b8d2e5cbecc51b819bb0e6bb8a2e9b34cc428a7`；
   - `packages/audio/alsa-lib/patches/alsa-0001-topology--correct-version-script-path.patch` 已恢复；仅保留 `alsa-lib-asound.conf_configdir.patch` + 该 topology 补丁；
   - `boot-trace.sh` 含 `R268` 注释、`early_pstore`、`dmesg-$n.log`，且 `capture_pstore` 位于 `=== BOOT` 之前。
2. 按发布流程在 `projects/Amlogic-ce/devices/Amlogic-ng/options` 升 `DUNE_RELEASE_TAG`（建议 `1.0.1R1beta113`），生成 `release-notes-1.0.1R1beta113`，同步 README/smoke 版本断言（按以往发布提交处理）。
3. 源码包：`alsa-lib-1.2.11.tar.bz2`、`alsa-utils-1.2.11.tar.bz2`（官方源，校验值见上；如果 WB 缓存仍是 1.2.16.1，需清旧包并重新下载 1.2.11）。

## 2. 构建

```bash
scripts/clean alsa-lib
scripts/clean alsa-utils
PROJECT=Amlogic-ce DEVICE=Amlogic-ng ARCH=arm make image
# 或 WB 流程：scripts/image release + scripts/image mkimage
```

注意：`alsa-lib` / `alsa-utils` 从 1.2.16.x 切回 1.2.11 属于降级，必须清理旧安装目录、build 目录与 stamp，避免 `libasound.so.2.0.0` / `aplay` / `amixer` 残留 1.2.16。若构建系统此前为 1.2.16 编过目标 target 依赖，按依赖链正常重编即可；不要复用 1.2.16 的 `libatopology.so.2.0.0` 安装产物（1.2.11 也可能生成该库，但版本串应为 1.2.11）。

## 3. 构建产物必检项

1. 解包 `target/SYSTEM`：
   - `usr/lib/libasound.so.2.0.0` 存在，`strings` 命中 `1.2.11`，不含 `1.2.16.1`；
   - `usr/bin/aplay` 存在且 `aplay --version`（或字符串）为 `1.2.11`；
   - `usr/bin/amixer` 存在（供 `soundconfig` 调用）；
   - `usr/lib/udev/rules.d/90-alsa-restore.rules` 仍含 `RUN+="soundconfig %k"`，`usr/bin/soundconfig` 或对应路径存在；
   - `usr/lib/libreelec/boot-trace.sh` 含 `R268`、`early_pstore`、`dmesg-$n.log`，且 `capture_pstore /sys/fs/pstore` 出现在 `=== BOOT #` 文本之前。
2. 记录 `libasound.so.2.0.0`、`aplay`、`boot-trace.sh` 的 SHA256，确认 `SYSTEM.md5`/`KERNEL.md5` 通过。
3. 确认 `dhdpci.ko` SHA256 仍为 `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`，`Image.lzo` 与 beta112 相同，避免误改内核/驱动。

## 4. 真机验收

1. 刷入 beta113，电视开启、HDMI 正常连接，冷启动：
   - 能否进入 CoreELEC 桌面；`boot-trace/boot-<n>.log` 是否出现 M1/M2/M3；
   - 连续重启 5 次（含重启菜单/断电冷启各至少 2 次），确认不再出现“启动约 9～10 秒硬复位”；
   - `aplay --version` 应回到 `1.2.11`，`aplay -l` 与 HDMI 立体声输出正常；Kodi 启动/播放/切换音频正常。
2. 若 beta113 仍循环：
   - 立即把 `/flash/boot-trace/` 全量打包回传（必须包含最新的 `pstore-*`、`pstore-systemd-*`、`dmesg-*.log`、`boot-*.log`、`boot-count`）；
   - 同时反馈失败前是否电视开启/HDMI 连接、是否刚做过 OTA 或断电。
3. 可选 A/B（beta112 上也可先做）：关闭电视或拔 HDMI 线后冷启动，观察是否能进入桌面并把结果反馈；该结果用于确认是否 HDMI/EDID 相关。

## 5. 后续计划（不在本轮构建范围）

- 若 beta113 回退 ALSA 后恢复稳定：暂保持 1.2.11；后续重试 ALSA 1.2.16.x 时，单独隔离 `soundconfig`/`amixer` 与 `libasound`（例如先禁用 udev `soundconfig` 观察），每次只改一个变量，并保留 R268 的 pstore/dmesg 取证。
- 若 beta113 仍循环且 `pstore-*` 有内容：按 panic 栈定位驱动/服务；若 `pstore-*` 仍为空但有 `dmesg-*.log`，重点查最后加载的模块/HDMI 与看门狗复位源（`CONFIG_AMLOGIC_WDT`、PMIC、`reset_hard` 来源）。