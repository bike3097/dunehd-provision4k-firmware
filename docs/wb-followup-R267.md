# R267 ALSA 用户态升级 WB 构建交接

- 固件：`1.0.1R1beta111`（源码已提交，未 WB 构建）
- 分支：`coreelec-21-cpm`
- 相关提交：`049bd26bbe`（alsa-lib/alsa-utils 升级）、`fdc771adc4`（R267 回执）
- 影响范围：仅用户态 ALSA；内核仍为 4.9.269，未改任何 `sound/` 驱动或 DTB。

## 1. 构建前核对

1. 拉取 `coreelec-21-cpm` 最新提交，确认包含 `049bd26bbe`。
2. 确认版本与设置：
   - `packages/audio/alsa-lib/package.mk`：`1.2.16.1`，SHA256 `f740db7f488255944ffd4428416ee3390a96742856916433df468c281436480e`。
   - `packages/audio/alsa-utils/package.mk`：`1.2.16`，SHA256 `092399d5e8749a1d5e188e393157521cec4b75693b60ebb79bbce728cff2232c`。
   - `packages/audio/alsa-lib/patches/` 仅保留 `alsa-lib-asound.conf_configdir.patch`（旧 topology 补丁已删除，避免与 1.2.16.1 冲突）。
3. 若按发布流程出下一版镜像，先在 `projects/Amlogic-ce/devices/Amlogic-ng/options` 升 `DUNE_RELEASE_TAG`（建议 `1.0.1R1beta112`）并生成对应 `release-notes-*`，同步 README/smoke 版本断言（按以往发布提交处理）。
4. 下载/准备源码包 `alsa-lib-1.2.16.1.tar.bz2`、`alsa-utils-1.2.16.tar.bz2`（WB 构建用官方源，校验值见上）。

## 2. 构建（必须在 beta111 基础上重编 ALSA 用户态包）

```bash
scripts/clean alsa-lib
scripts/clean alsa-utils
PROJECT=Amlogic-ce DEVICE=Amlogic-ng ARCH=arm make image
# 或 WB 流程：scripts/image release + scripts/image mkimage
```

- `alsa-lib 1.2.16.1` 会同时生成 `libasound.so.2.0.0` 与 `libatopology.so.2`；`alsa-utils 1.2.16` 依赖 `libatopology` 与 target `ncurses`，需确认 `alsamixer` 也实际编出。
- Kodi 等功能包不强制重编：`libasound.so.2` SONAME/ABI 未变，运行时使用新库；若构建系统因依赖链自动重编，照常执行即可。
- 不要在增量构建中复用旧的 `alsa-lib` / `alsa-utils` 安装目录与 stamp，否则 `aplay` 仍可能是 1.2.11。

## 3. 构建产物必检项

1. 解包 `target/SYSTEM`，确认 `/usr/lib/libasound.so.2.0.0` 存在且版本串为 `1.2.16.1`（`strings`/`grep -a` 查 `1.2.16.1`）；确认 `/usr/lib/libatopology.so.2.0.0` 存在。
2. 查 `/usr/bin/aplay` 可执行文件与 `alsamixer` 存在；`strings` 检查不再出现旧版 `1.2.11`。
3. 查 `/usr/lib/alsa/` 插件目录与 `/etc/asound.conf` 相关配置仍由原包安装逻辑保留；`alsa-lib-asound.conf_configdir.patch` 已生效（配置搜索含 `/run/asound.conf` 与 `/storage/.config/asound.conf`）。
4. 记录镜像 `libasound.so.2.0.0`、`aplay` 的 SHA256，并确认 `SYSTEM.md5`/`KERNEL.md5` 通过。

## 4. 真机验收（刷入下一版 beta 镜像后）

1. 进入 CoreELEC 桌面，终端确认：
   - `aplay --version` 输出 `aplay: version 1.2.16`；
   - `aplay -l` 正常列出 `AML-AUGESOUND`（HDMI / SPDIF）；`alsamixer` 可打开。
2. 音频回归：
   - HDMI 直连 32L1500C：PCM 2.0 立体声正常、无爆音/断音；
   - SPDIF / 外接音频设备（如接有）：PCM 输出正常；
   - Kodi：启动、暂停、切歌、拖动、退出；音量 0–100；长时间播放 5 分钟；
   - 休眠/唤醒/重启后声卡仍可用、音量状态保持。
3. 若发现无声音、爆音、Kodi 启动失败或声卡丢失，保留 `kodi.log` 与 `dmesg`，回退方案为 revert `049bd26bbe` 后重编 ALSA 用户态包。

## 5. 已知限制

- 本交接不包含内核 ALSA/HDMI/T9015 驱动改动。
- 4.9 的 `snd-aloop` 没有 5.15+ 的 shared sound-timer 实现，CVE-2026-139273 不适用于当前 4.9.269 aloop；无需为该 CVE 回填。
- 真机验收未执行前，不将 ALSA 升级视为已完成镜像验证。