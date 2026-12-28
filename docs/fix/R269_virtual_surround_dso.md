# R269 轻量 TV 立体声虚拟环绕（ALSA vsurround 插件）原型

## 1. 目标与边界

- 目标设备：腾讯极光 4 Pro（CoreELEC 21 / Amlogic 4.9.269）+ 东芝 32L1500C 双声道电视扬声器。
- 输入输出：立体声 PCM 2.0；默认完全旁路（bit-exact），不改既有音频行为。
- 定位：轻量“空间增强”原型——通过侧声道去低频、全通旋转、短延迟扩散和软限幅，在电视自带左右扬声器上扩大声场、增加包围感；不是真正的 5.1/7.1 解混，也不是耳机 HRTF。
- 不改内核 ALSA 驱动/DTB/Kodi 二进制；只新增用户态 ALSA PCM 插件与配置/菜单入口。

## 2. 算法（`src/vsurround_core.c`）

对每个双声道采样 `L,R`：

1. `M=(L+R)/2`，`S=(L-R)/2`；中置/对白保持在 `M`，不做混响。
2. 侧声道做两级一阶高通（`bass_mono_hz`，默认 180Hz，总斜率 12dB/oct），把反相低频留在中置，避免电视箱体共振和糊低音。
3. 侧声道经过两个一阶全通（450Hz / 1800Hz），只旋转相位、不改变幅频响应；再做 `width`（默认 1.45）倍扩展。
4. 侧声道加入 `decor_delay_ms`（默认 0.35ms）短延迟分量，`ambience`（默认 0.30）控制混合量，制造早期扩散感；延迟只作用于侧声道，不影响 `M`。
5. 输出 `L'=(M+side)*gain`、`R'=(M-side)*gain`，经阈值 0.92 的平滑软限幅器（`soft_limit`），防止电视扬声器削波。

默认参数见 `packages/audio/alsa-plugins-vsurround/config/vsurround.conf.sample`；`enable=0` 时插件内部直接 `snd_pcm_areas_copy`，逐字节旁路。

## 3. 实现与接入

新增包 `packages/audio/alsa-plugins-vsurround`：

- `src/vsurround_core.c/.h`：纯 C DSP 核心（无 ALSA 依赖，可主机单测）。
- `src/pcm_vsurround.c`：ALSA `snd_pcm_extplug` 插件，导出 `libasound_module_pcm_vsurround.so`（安装到 `/usr/lib/alsa/`）。
  - 支持 S16_LE / S32_LE / FLOAT_LE；
  - 声道数 2..8：仅 2 声道处理，3..8 声道按原样直通；
  - 2 声道地图补全（FL/FR/FC/RL/RR/LFE/SL/SR 标准表）。
  - 每次 ALSA `prepare` 重读 `/storage/.config/vsurround.conf`，改配置后在下次打开/重启播放生效。
- `packages/audio/alsa-plugins-vsurround/package.mk`：`PKG_URL=""` 本地源码 manual 构建；编译必须带 `-DPIC`，否则 `SND_DLSYM_BUILD_VERSION` 会引用未导出的 `snd_dlsym_start`。
- `projects/Amlogic-ce/devices/Amlogic-ng/options`：`ADDITIONAL_PACKAGES` 加入 `alsa-plugins-vsurround`。

### 3.1 ALSA 默认链路接入

修改 `projects/Amlogic-ce/filesystem/usr/share/alsa/cards/AML-AUGESOUND.conf`：

- `AML-AUGESOUND.pcm.hdmi.0`：`hooks -> hw:0,0(S16_LE)` 外再包一层 `vsurround`；Kodi 在 PCM-only 电视（本机 32L1500C）上使用的 `ALSA:hdmi:CARD=AMLAUGESOUND,DEV=0` 会自动经过插件。
- `AML-AUGESOUND.pcm.surround71.0`：`softvol -> vsurround -> plug -> hw:0,3`；Kodi 在支持直通/多声道输出的设备上使用 `ALSA:surround71:...` 时，2 声道 PCM 也会经过插件，多声道仍直通。
- `AML-AUGESOUND.pcm.iec958.0` **未改动**：AC3/EAC3/DTS/TrueHD 源码透传仍走原 `iec958` 设备，不经过虚拟环绕插件。
- 配置文件缺失或 `enable=0` 时插件逐样本直通，默认不改变现有听感。

### 3.2 控制入口

- Kodi 菜单：`插件/程序` → `DuneHD 增强功能` → `音频` → `TV 立体声虚拟环绕（PCM 2.0）`，可选开启/关闭；调用 `vsurround-ctl.sh`。
- 命令行：
  - `/usr/lib/coreelec/vsurround-ctl.sh status`
  - `/usr/lib/coreelec/vsurround-ctl.sh on` / `off` / `reset`
  - `/usr/lib/coreelec/vsurround-ctl.sh set width=1.6`（支持 `width`、`ambience`、`bass_mono_hz`、`decor_delay_ms`、`gain`）
- 配置：`/storage/.config/vsurround.conf`；样例 `/usr/config/vsurround.conf.sample`（首次开机会由 userconfig-setup 复制为 `.sample` 保留，不自动启用）。

## 4. 验证记录

- 主机单测（`packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`）：
  - ASan/UBSan 通过；
  - 默认关闭逐字节旁路；
  - 中置 L=R 保持严格居中且 0dB（`gain=1` 时电平不变）；
  - 2kHz 反相侧信号扩展后侧能量提升；
  - 60Hz 反相低频经二阶侧高通后侧能量被压到 10% 以下；
  - 满幅反相输入经软限幅后输出有界、无 NaN/Inf。
  - 本机 libasound + `null` 从设备加载插件，`enable=0/1` 均可正常打开/写入 480 帧。
- 本机 `gcc -std=gnu11 -DPIC -fPIC -shared` 编译插件通过；`nm -D` 确认无 `snd_dlsym_start` 未定义符号。
- `sh scripts/smoke-test-dune`：`PASS=373 FAIL=0 SKIP=113`（源码树未构建镜像，镜像级判据为 SKIP；R269 门禁 PASS）；`bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`（仅交叉 ASan 工具缺失跳过）；ALSA 声卡配置已用 alsa-lib 配置解析器验证语法通过。真机听感与稳定性尚未验证。

## 5. 已知限制与调参建议

- 2 声道电视扬声器无法产生真实后方/上方声像；本原型主要改善声场宽度和包围感，效果约 10%~25%，取决于电视摆放、观看距离和内容混音。
- 默认参数偏保守；若人声发虚或空间感过强：先降低 `ambience`（0.15~0.2）或 `width`（1.25~1.35）；若觉得变化太小：可逐步试 `width=1.6`、`ambience=0.4`，不建议超过 1.8/0.5。
- 开启后仅处理 PCM 2.0；源码透传（`iec958`）不受影响。如果使用多声道 PCM 输出，插件自动旁路。
- 修改配置后需重新开始播放或重启 Kodi；若发现无声音，先执行 `vsurround-ctl.sh off` 并重启 Kodi，仍异常则回退本次固件改动（移除 `AML-AUGESOUND.conf` 的 `vsurround` 包装与插件包）。