# R280 启动日志低风险清理（R278 源码复查结论落地）

> 对象：Dune HD Pro Vision 4K / Tencent Aurora 4Pro，目标版本 `1.0.1R1beta121`
> 依据：`docs/fix/R278_beta119_full_log_audit.md` 逐项日志归类与仓库只读源码复查
> 范围：仅两项仓库内完全可控、低风险的日志清理；**不与驱动或虚拟环绕功能改动混合**

## 一、结论与取舍

R278 归类项经源码复查后，只有 2 项值得处理：

| 项 | 源码位置 | 可控性 | R280 决策 |
|---|---|---|---|
| `90-alsa-restore.rules NAME="snd/%k"` | `packages/audio/alsa-utils/udev.d/90-alsa-restore.rules:5` | 仓库自定义规则，完全可控 | **改**：去掉 `NAME="snd/%k"`，保留 `RUN+="soundconfig %k"` |
| `KODI_AE_SINK env variable is deprecated`（两行） | `projects/Amlogic-ce/packages/mediacenter/kodi/{config/kodi.conf.in,package.mk,scripts/kodi.sh}` | 仓库内完全可控 | **改**：`kodi.sh` 固定 `ENV_ARGS="--audio-backend=alsa"`，移除旧环境变量 |
| 103 `dhdpci.ko` 首载重试 / `disagrees about version of symbol` / `__local_bh_enable_ip` / `dhd_tcpack_suppress_set` | 预编译 ELF `103.20.56.42`，无 103 源码 | 不可优雅改 | 不改；v6.12 有界 info + `HEALED_NOISE` 归类 |
| `unset environment variable KODI_DEBUG` / `bpf-firewall` / `/etc/credstore` | 上游 systemd 255.4 + 内核 4.9 | 改 init 风险最高 | 不改 |
| `udevadm Unknown device "/sys/bus/sdio/devices/*"` | 仓库无该字符串来源 | 需真机定位 PID 父进程 | 不盲改 |
| `smbpasswd did not exist` / `inputstream.ffmpegdirect` info / `Player.GetProperties -32602` | 正常行为 / Kodi info 级 / 真机临时测试脚本参数误写 | 无需改固件 | 不改 |

## 二、具体改动

1. **ALSA udev 规则**：`packages/audio/alsa-utils/udev.d/90-alsa-restore.rules`
   - 由 `KERNEL=="controlC[0-9]*",  NAME="snd/%k", ACTION=="add", RUN+="soundconfig %k"`
   - 改为 `KERNEL=="controlC[0-9]*",  ACTION=="add", RUN+="soundconfig %k"`
   - 内核 devtmpfs 已创建 `/dev/snd/controlC*`，udev 再做同路径重命名无必要；节点路径和 `soundconfig` 音量恢复行为不变。`alsa-utils/package.mk` 删除上游默认规则并安装本文件的逻辑不动。

2. **Kodi 音频后端迁移**：仅改 Amlogic-ce 设备项目副本，不动 `Amlogic-ne` 与 `packages/` 通用副本
   - `config/kodi.conf.in`：删除 `KODI_AE_SINK=@KODI_AE_SINK@`，保留 `HOME`、`KODI_TEMP`、`KODI_HOME`。
   - `package.mk`：删除 `KODI_PIPEWIRE_SUPPORT` / `KODI_PULSEAUDIO_SUPPORT` / `KODI_ALSA_SUPPORT` 条件选择块，改为直接 `cp ${PKG_DIR}/config/kodi.conf.in ${INSTALL}/usr/lib/kodi/kodi.conf`；后续 `DISPLAY`/`WAYLAND_DISPLAY` 追加逻辑不变。
   - `scripts/kodi.sh`：删除 `if [ -n "$KODI_AE_SINK" ]` 的 deprecated 提示与映射分支，固定 `ENV_ARGS="--audio-backend=alsa"`；末行 `/usr/lib/kodi/kodi.bin $ENV_ARGS $SAVED_ARGS` 不变。
   - 与 beta120 真机实际解析结果（`KODI_AE_SINK=ALSA` → `--audio-backend=alsa`）完全等价，启动 journal 少两行提示。

## 三、验收要点（真机待执行）

- 冷启动后 `ls -l /dev/snd/controlC*` 存在且权限正常，ALSA 音量恢复生效（`alsactl` / `soundconfig` 无报错）。
- `journalctl -u kodi` 无 `KODI_AE_SINK env variable is deprecated`，Kodi 进程实际带 `--audio-backend=alsa`（`tr '\0' ' ' < /proc/$(pidof kodi.bin)/cmdline`）。
- 音频透传、虚拟环绕开关与预设切换、蓝光 ISO 播放后 Kodi 退出保持 beta120 行为；`dune-selftest v6.12` 仍 `FAIL=0 WARN=0`。
- 若 `/dev/snd/controlC*` 异常或音量不恢复，回退本文件第 5 行 `NAME="snd/%k"` 即可；KODI_AE_SINK 迁移回退为恢复三处原文件。

## 四、其余保留项的根治路径

103 基线的真正根治不是屏蔽日志，而是驱动移植：以 101 同树源码（可零 `disagrees`、零 `__local_bh_enable_ip`）为基线，定位并修复 `dhdpcie_download_code_file` 之后的硬复位（R274），再替换 103 overlay 并取消 `ap6xxx-aml/package.mk` 的 `rm -f dhdpci.ko`。这需要独立真机抓包/波形取证与多轮启动验证，属于新课题。
