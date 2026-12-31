# R279 beta119 虚拟环绕默认预设效果不明显：DSP 强化与旧配置自动迁移

## 问题与真机依据（beta119，2026-12-31 22:12 SSH 实测）

用户反馈：虚拟环绕已开启、预设为默认 `standard`，播放时听感变化不明显。

真机采集证据（beta119）：
- `vsurround-ctl.sh status`：`vsurround: on (plugin present, override present, config /storage/.config/vsurround.conf)`；
  `vsurround-kodi: device=ALSA:hdmi:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND covered=yes channels=2.0`；
  `vsurround-preset: standard width=1.45 ambience=0.30 bass_mono_hz=180 decor_delay_ms=0.35 gain=0.95`。
- 播放会话中 `/proc/<kodi.bin>/maps` 含 3 段 `libasound_module_pcm_vsurround.so` 映射。
- `/proc/asound/card0/pcm0p/sub0/hw_params`：`S16_LE / channels 2 / rate 48000`；`status`：`state: RUNNING`。
- `kodi.log` 显示播放 `emby://play/14900.iso` 走 FastVFS；无 `kodi_crash.log`。

结论：插件确实被 Kodi 加载并参与 2.0 PCM 输出，**不是未启用/未命中链路**；问题是 DSP 原型本身过于保守。

## 根因（旧 R269 算法与默认值）

旧默认 `standard`：`width=1.45, ambience=0.30, decor_delay_ms=0.35, gain=0.95`。

- 中置 `M=(L+R)/2` 完全不动，只有侧信号 `S=(L-R)/2` 被展宽，因此纯中置对白本来就不会变化；
  影片/音乐里大多数立体声与环绕下混内容在侧声道上，但旧参数只做到约 10%~25% 的轻微听感（R269 文档已自述）。
- `decor_delay_ms=0.35` 在 48 kHz 下只有约 17 个采样，属于低于 3 ms 的梳状滤波/相位展宽，不是人耳能明确感知的早期侧向反射。
- 旧 `strong` 也只有 `width=1.75 ambience=0.45 delay=0.45ms`。

## R279 改动

### 1. DSP 核心（`packages/audio/alsa-plugins-vsurround/src/vsurround_core.{c,h}`）

- 延迟缓冲 `VSURROUND_DELAY_MAX` 512 → **6144** 采样（30 ms @ 192 kHz = 5760，留舍入余量）；
  `decor_delay_ms` 解析/初始化钳制上限 1.5 ms → **30.0 ms**（`VSURROUND_DELAY_MAX_MS`）。
- 侧声道延迟改为**双抽头早期反射**：读取环形缓冲时取全长延迟样本（65%）+ 半延迟样本（35%），
  即 `delayed = 0.65*full + 0.35*half`；`standard` 对应 **7 ms + 14 ms** 两次侧向反射，比单一短延迟更接近空间扩散、减少梳状音染。
- 新默认值（= `standard`）：`enable=0, width=2.00, ambience=0.70, bass_mono_hz=180, decor_delay_ms=14.0, gain=0.90`。
- 保留：中置 M 不进延迟/全通（对白仍居中）；侧声道 12 dB/oct 低切 `bass_mono_hz=180`（低频保持单声道居中）；
  两道一阶全通（450/1800 Hz）；软限幅阈值 0.92；`enable=0` 位精确旁路；1 声道与 3..8 声道 PCM 位精确直通。
- `upgrade_legacy_preset()`：加载配置时若五参数精确等于 beta119 及更早的旧预设元组，在内存中升级为新预设；
  自定义值不改。

### 2. 预设（`vsurround-ctl.sh` / `vsurround.conf.sample` / 菜单说明）

| 预设 | beta119 旧值（width/ambience/delay/gain） | R279 新值（width/ambience/delay/gain） |
|---|---|---|
| light | 1.20 / 0.15 / 0.25 ms / 0.98 | **1.50 / 0.35 / 8.0 ms / 0.95** |
| standard（默认） | 1.45 / 0.30 / 0.35 ms / 0.95 | **2.00 / 0.70 / 14.0 ms / 0.90** |
| strong | 1.75 / 0.45 / 0.45 ms / 0.92 | **2.00 / 1.00 / 18.0 ms / 0.86** |

`bass_mono_hz` 三档均保持 180。配置样例与新装默认同步为新 `standard`（仍默认 `enable=0`，不自动开启）。

### 3. OTA 后旧 `/storage/.config/vsurround.conf` 自动迁移（关键）

`/storage` 跨 OTA 保留，beta119 真机配置里仍是旧 `standard` 数值（`1.45/0.30/0.35/0.95`，当前 `enable=0`）。
如果只改内置默认值，升级后旧配置文件仍会让插件读到旧参数，因此做了双保险：

1. **控制脚本**：`migrate_legacy_preset()` 在任意子命令分发前执行（`on/off/status/preset/set/reset`），
   若配置五元组精确匹配旧 `light/standard/strong`，把文件改写为新对应预设，保留 `enable` 行与其它行；
   非旧预设元组的自定义参数保持原样。`current_preset()` 因此能正确显示 `standard`。
2. **插件解析器**：`vsurround_params_load()` 末尾调用 `upgrade_legacy_preset()`，即使 OTA 后 Kodi 先启动、
   脚本尚未执行，只要旧配置 `enable=1` 也会直接按新预设渲染；下次脚本执行时再落盘迁移。

## 客观离线验证（主机 DSP / ALSA file 端到端）

- 主机测试：`sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` 全部通过：
  - 核心 ASan/UBSan 单测（新默认值、旧预设迁移、自定义不迁移、延迟 30 ms 钳制、48k 14 ms=672 采样、192k 30 ms=5760 采样、中置严格居中、60 Hz 反相低频抑制、满幅有界）；
  - 插件经 ALSA null slave 加载（S16/S32/FLOAT/1ch/6ch/2ch）；
  - ALSA file slave 三格式 `enable=0` 位精确旁路、`enable=1` 输出改变；
  - 控制脚本状态/预设/旧预设迁移与重启调度；`test_vsurround_menu.py`。
- 主机 48 kHz 确定性测试信号量化（仅离线计算，非真机听感）：
  - 0.35 幅度白噪声立体声：侧能量输入比旧 `standard` 1.85×（+2.7 dB）→ 新 `standard` 3.22×（+5.1 dB）；
  - 440 Hz 相位差 0.6 立体声：侧能量比 1.57× → 3.10×；输出不触发限幅（0 个样本贴顶）；
  - 新 `light` 1.95×（+2.9 dB）、新 `strong` 3.12×（+4.9 dB，反射更长/环境更满，非单纯更响）。
- 设计上对白仍来自 M 且 `width/ambience` 只进入 S，中置台词/人声不会被展宽；纯单声道内容只会因总增益 0.90 略降 1.1 dB。

## 未验证项与真机验收（beta120）

当前 Windows 真机环境离线、beta120 尚未构建，**R279 仅完成主机测试与提交，未在真机听感验证**。

验收步骤：
1. beta120（必须同时包含 R277 的 kodi.bin 重编与 R279 的 ALSA 插件/脚本重编）升级后，SSH 执行：
   `/usr/lib/coreelec/vsurround-ctl.sh status`，应显示 `vsurround-preset: standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`（旧配置会被自动迁移）。
2. 若当前是关，执行 `/usr/lib/coreelec/vsurround-ctl.sh on --restart`，确认重启干净（配合 R277 不应再出现 SIGKILL/超时）。
3. 播放带立体声效果/环绕下混的影片或音乐，菜单切换 标准/轻/强 A/B：
   - 标准应明显比 beta119 宽、有包围感，且对白仍居中；
   - 若觉得反射过强/回声，可切 轻；若追求最宽可选 强；也可 `set width=... ambience=... decor_delay_ms=... gain=...` 自定义。
4. 验证 `enable=0` 与 3..8 声道直通、无削波爆音；`dune-selftest.sh` FAIL=0；`systemctl --failed` 为空；无 `kodi_crash.log`。
5. 注意：真机当前 `vsurround` 为 off（beta119 测试遗留），升级后如需默认体验请通过菜单开启。

## 提交内容

- `packages/audio/alsa-plugins-vsurround/src/vsurround_core.{c,h}`
- `packages/audio/alsa-plugins-vsurround/config/vsurround.conf.sample`
- `packages/audio/alsa-plugins-vsurround/tests/{test_vsurround.c,run_host_tests.sh}`
- `packages/addons/script/dune-features/scripts/vsurround-ctl.sh`
- `scripts/smoke-test-dune`（R272 旧 token 同步 + R279 门禁）
- `docs/fix/R279_virtual_surround_effect_stronger.md`
- `docs/wb-followup-R279.md`
