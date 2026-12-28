# R267 ALSA 用户态升级（alsa-lib 1.2.16.1 / alsa-utils 1.2.16）

> **R268 回退说明（2026-12-28）**：beta112 刷入后出现启动约 9～10 秒反复硬复位，当前已按本文件回退方案将 `alsa-lib`/`alsa-utils` 紧急回退到 1.2.11（见 `docs/fix/R268_beta112_bootloop_hotfix.md`）。本文件保留作为 1.2.16.x 升级与复测记录，后续重试时需先隔离 `soundconfig`/`amixer` 与 `libasound` 变量。


> 范围：仅升级用户态 ALSA，不改内核 4.9.269 的 sound/ALSA 驱动；源码分支 `coreelec-21-cpm`。

## 一、改动

- `packages/audio/alsa-lib/package.mk`：`1.2.11` → `1.2.16.1`，SHA256 `f740db7f488255944ffd4428416ee3390a96742856916433df468c281436480e`。
- `packages/audio/alsa-utils/package.mk`：`1.2.11` → `1.2.16`，SHA256 `092399d5e8749a1d5e188e393157521cec4b75693b60ebb79bbce728cff2232c`。
- 删除 `packages/audio/alsa-lib/patches/alsa-0001-topology--correct-version-script-path.patch`：该修复已并入上游 1.2.16.1（`src/topology/Makefile.am` 已使用 `$(srcdir)/Versions`），保留会导致构建失败。
- 保留 `packages/audio/alsa-lib/patches/alsa-lib-asound.conf_configdir.patch`，已在 1.2.16.1 上 `--fuzz=0` 通过。

## 二、验证

- 官方源码包下载并校验 SHA256，与 `package.mk` 一致。
- 本机 `alsa-lib 1.2.16.1` 配置、编译、安装通过；`alsa-utils 1.2.16`（排除 `alsamixer`，本机无 curses 头文件）编译通过，`aplay --version` 输出 `1.2.16`，`speaker-test 1.2.16` 可运行。
- aarch64 交叉编译：`alsa-lib 1.2.16.1` 生成有效 ARM aarch64 `libasound.so.2.0.0`；`alsa-utils 1.2.16`（排除 `alsamixer`）生成 ARM aarch64 `aplay`/`amixer` 可执行文件。
- 仓库 `package.mk` 的 `PKG_CONFIGURE_OPTS_TARGET` 未改动；`alsa-utils` 依赖链仍包含 `ncurses`，目标镜像构建时应按原配置编出 `alsamixer`。
- `git diff --check` 通过，无空白错误。

## 三、未完成 / 限制

- 未执行完整 CoreELEC/WB 镜像构建，也未做真机音频回归；本次源码需下次 WB 构建才进入镜像。
- 内核 ALSA 驱动（`sound/`、T9015/TDM/HDMI/SPDIF）未升级，保持 4.9.269 基线。
- 真机需补测：HDMI PCM、SPDIF、T9015/模拟输出、Kodi 启停/切歌/拖动、音量与休眠唤醒后的声卡状态。

## 四、后续

1. 下次 WB 构建后检查镜像内 `libasound.so.2` 与 `aplay` 版本。
2. 已核对 4.9.269 的 `sound/drivers/aloop.c`：不包含 5.15+ 的 shared sound-timer 实现，CVE-2026-139273 不适用于当前 4.9 aloop，无需为该 CVE 回填。