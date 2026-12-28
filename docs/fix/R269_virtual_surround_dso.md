# R269 轻量 TV 立体声虚拟环绕（ALSA vsurround 插件）原型

## 1. 目标与边界

- 目标设备：腾讯极光 4 Pro（CoreELEC 21 / Amlogic 4.9.269）+ 东芝 32L1500C 双声道电视扬声器。
- 输入输出：立体声 PCM 2.0；默认完全旁路且**默认不接入任何 ALSA 默认链路**，刷入后系统音频链路与 beta113 完全一致。
- 定位：轻量“空间增强”原型——选择性扩展侧声道、全通旋转、短延迟去相关和软限幅，在电视自带左右扬声器上扩大声场、增加包围感；不是真正的 5.1/7.1 解混，也不是耳机 HRTF。
- 不改内核 ALSA 驱动/DTB/Kodi 二进制；只新增用户态 ALSA 插件、可选覆盖配置与菜单入口。

## 2. 算法（`src/vsurround_core.c`）

依据公开空间音频资料（ALSA external filter plugin 文档；Auro-Space 白皮书对 decorrelation/XTC 的说明；Eilex PRISM 对“只扩展侧向成分、保留对白居中”的描述；Amazon Science 对双扬声器 CTC 甜点区/归一化的说明）采用保守的侧向增强方案，避免在电视近距离扬声器上引入不稳定串扰抵消：

1. `M=(L+R)/2`，`S=(L-R)/2`；中置/对白保持在 `M`，不做混响。
2. 侧声道做两级一阶高通（`bass_mono_hz`，默认 180Hz，总斜率 12dB/oct），把反相低频留在中置，避免电视箱体共振和糊低音。
3. 侧声道经过两个一阶全通（450Hz / 1800Hz），只旋转相位、不改变幅频响应；再做 `width`（默认 1.45）倍扩展。
4. 侧声道加入 `decor_delay_ms`（默认 0.35ms）短延迟分量，`ambience`（默认 0.30）控制混合量，制造早期扩散感；延迟只作用于侧声道，不影响 `M`。
5. 输出 `L'=(M+side)*gain`、`R'=(M-side)*gain`，经阈值 0.92 的平滑软限幅器（`soft_limit`）。

默认参数见 `packages/audio/alsa-plugins-vsurround/config/vsurround.conf.sample`；`enable=0` 时插件内部直接 `snd_pcm_areas_copy`，逐字节旁路。

## 3. 实现与安全接入

新增包 `packages/audio/alsa-plugins-vsurround`：

- `src/vsurround_core.c/.h`：纯 C DSP 核心（无 ALSA 依赖，可主机单测）。
- `src/pcm_vsurround.c`：ALSA `snd_pcm_extplug` 插件，导出 `libasound_module_pcm_vsurround.so`（安装到 `/usr/lib/alsa/`）。
  - 支持 S16_LE / S32_LE / FLOAT_LE；声道数 2..8：仅 2 声道处理，3..8 声道原样直通；
  - 2..8 声道标准 chmap（FL/FR/FC/RL/RR/LFE/SL/SR）；
  - 配置异常、非 2 声道、未知格式或 `enable=0` 时一律 fail-safe 直通，不返回写失败；
  - 每次 ALSA `prepare` 重读 `/storage/.config/vsurround.conf`。
- `config/vsurround-asound.conf`：**可选** ALSA 覆盖模板（安装到 `/usr/share/vsurround/vsurround-asound.conf`），复制 stock `pcm.!hdmi` / `pcm.!surround71` 定义，仅把 `type empty` 换成 `type vsurround` 并加 `config`；保留原始 `@args`、slave 引用和 `hint`（Kodi 仍看到原设备名/描述），`pcm.!iec958` 完全不受影响。
- `config/vsurround.conf.sample`：安装到 `/usr/config/vsurround.conf.sample`（仅样例，默认 `enable=0`）。
- `package.mk`：`PKG_URL=""` 本地源码 manual 构建；必须带 `-DPIC`，否则 `SND_DLSYM_BUILD_VERSION` 引用未导出的 `snd_dlsym_start`。

### 3.1 默认链路完全不动（刷入安全关键）

- **未修改** `projects/Amlogic-ce/filesystem/usr/share/alsa/cards/AML-AUGESOUND.conf`（保持 beta113 stock：`hdmi`/`iec958`/`surround71`/`default` 原样）。
- 在 `packages/audio/alsa-lib/patches/alsa-lib-asound.conf_configdir.patch` 的顶层配置加载列表中追加 `/storage/.config/vsurround-asound.conf`（原有 hook `errors false`，文件不存在时完全忽略；官方 ALSA 配置加载机制）。
- 因此刷入默认启动时：
  - `/storage/.config/vsurround-asound.conf` 不存在；
  - `alsa.conf` 不加载任何 vsurround 覆盖；
  - Kodi/所有 ALSA 客户端走 stock `pcm.hdmi` / `pcm.surround71` / `pcm.iec958`，不加载插件 `.so`；
  - 即使插件二进制/覆盖模板本身有问题，也不会影响开机、Kodi 主界面或默认音频。

### 3.2 按需开启与回退

- 控制脚本：`/usr/lib/coreelec/vsurround-ctl.sh`
  - `on [--restart]`：先检查插件与模板存在，再原子复制模板到 `/storage/.config/vsurround-asound.conf` 并写 `enable=1`；失败则保持 stock 并返回非 0。
  - `off [--restart]`：删除 `/storage/.config/vsurround-asound.conf` 并写 `enable=0`（恢复 stock 配置）。
  - `reset [--restart]`：恢复样例默认值并删除覆盖文件。
  - `status`：输出 `on` 仅在 `enable=1` 且覆盖文件存在时；同时显示 plugin/override 状态。
  - `set key=value`：调 `width`、`ambience`、`bass_mono_hz`、`decor_delay_ms`、`gain`。
  - 为什么必须重启 Kodi：ALSA 配置由每个进程在启动时缓存，Kodi 运行中改写配置文件不会重新读取；`--restart` 通过 `systemctl restart kodi.service`（延迟约 1s，后台执行）使新配置生效。菜单开关自动带 `--restart`。
- Kodi 菜单：`插件/程序` → `DuneHD 增强功能` → `音频` → `TV 立体声虚拟环绕（PCM 2.0）`，开启/关闭后自动安排重启 Kodi 重新加载 ALSA 配置。
- 若开启后异常：菜单选关闭（或 SSH 执行 `vsurround-ctl.sh off --restart`）即可回到 stock；即使无法操作，只要删除 `/storage/.config/vsurround-asound.conf` 重启即恢复，无需刷机。

## 4. 验证记录

- 主机单测（`packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`）：
  - ASan/UBSan 通过；
  - 默认关闭逐字节旁路；
  - 中置 L=R 保持严格居中且 0dB（`gain=1` 时电平不变）；
  - 2kHz 反相侧信号扩展后侧能量提升；
  - 60Hz 反相低频经二阶侧高通后侧能量被压到 10% 以下；
  - 满幅反相输入经软限幅后输出有界、无 NaN/Inf；
  - 本机 libasound + null 从设备加载插件，`enable=0/1` 下均覆盖 S16_LE / S32_LE / FLOAT_LE × 2 声道以及 S16_LE × 6 声道，全部可正常打开并写入 480 帧。
  - 优化中发现并修复：extplug 客户端与从设备未联动时 S32/FLOAT 可能协商出不同格式，transfer 返回 0 导致 `snd_pcm_writei` 死等；已对 FORMAT/CHANNELS 调用 `snd_pcm_extplug_set_param_link(..., 1)`，并把未知格式/通道异常收敛为直通。
- ALSA 配置机制验证：
  - alsa-lib 1.2.11 配置补丁在干净 1.2.11 源码 `--fuzz=0` 应用通过；
  - 用主机 alsa-lib 配置树验证：顶层 `@hooks` 加载的可选文件可覆盖后续 `pcm.hdmi` 别名；`test_config_override` 验证实际模板加载后 `pcm.hdmi.type=pcm.surround71.type=vsurround`、`pcm.iec958` 未被包装；
  - 用主机 alsa-lib 打开 `hdmi` 覆盖节点（`type vsurround` + `slave.pcm @func refer`，含完整 `@args`/`hint`）成功；
  - stock `AML-AUGESOUND.conf` 经 alsa-lib 配置解析器语法验证通过；
  - `vsurround-ctl.sh` 状态转换回归（off→on→off、set enable=1→reset）通过。
- 仓库门禁：`sh scripts/smoke-test-dune` R269 PASS；`bash scripts/lint.sh -v` PASS。真机听感与稳定性尚未验证。

## 5. 已知限制与调参建议

- 2 声道电视扬声器无法产生真实后方/上方声像；本原型主要改善声场宽度和包围感，效果约 10%~25%，取决于电视摆放、观看距离和内容混音。
- 默认参数偏保守；若人声发虚或空间感过强：先降低 `ambience`（0.15~0.2）或 `width`（1.25~1.35）；若觉得变化太小：可逐步试 `width=1.6`、`ambience=0.4`，不建议超过 1.8/0.5。
- 开启后仅处理 PCM 2.0；源码透传（`iec958`）不受影响。如果使用多声道 PCM 输出，插件自动旁路。
- 修改配置后需重新开始播放或重启 Kodi；当前默认关闭，必须通过菜单或 `vsurround-ctl.sh on --restart` 主动启用。
