# WB 增量构建交接（R279 → beta120，与 R277 同包）

## 背景

beta119 真机 SSH 实测：虚拟环绕 `standard` 已开启且插件加载进 Kodi（`/proc/<kodi.bin>/maps` 3 段、PCM `S16_LE 2ch 48000 RUNNING`），但用户听感效果不明显。根因是 R269 原型默认参数过于保守：`width=1.45 ambience=0.30 decor_delay_ms=0.35ms`（≈17 采样，只是梳状相位展宽）。R279 强化 DSP 并把旧预设配置自动迁移到新预设。详见 `docs/fix/R279_virtual_surround_effect_stronger.md`。

## 需要进入 beta120 的改动

1. `packages/audio/alsa-plugins-vsurround/src/vsurround_core.{c,h}`
   - `VSURROUND_DELAY_MAX 512 → 6144`，`VSURROUND_DELAY_MAX_MS 30.0f`；`decor_delay_ms` 钳制上限 30 ms。
   - 侧声道改双抽头早期反射（全长 65% + 半延迟 35%）。
   - 新默认 standard：`width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`。
   - 加载配置时 `upgrade_legacy_preset()` 把旧 light/standard/strong 精确元组升级为新值（内存中，自定义不改）。
   - **必须重新编译 `libasound_module_pcm_vsurround.so`**（C 源码改动），并打包进镜像 `/usr/lib/alsa/`。
2. `packages/audio/alsa-plugins-vsurround/config/vsurround.conf.sample`
   - 新预设注释与默认 sample 值同步；仍为 `enable=0`（不得在 `/usr/config` 放自动启用覆盖模板）。
3. `packages/addons/script/dune-features/scripts/vsurround-ctl.sh`
   - `preset_values()` 三档新值：light `1.50/0.35/8.0/0.95`、standard `2.00/0.70/14.0/0.90`、strong `2.00/1.00/18.0/0.86`；
   - 新增 `migrate_legacy_preset()`，主流程分发前调用：把 `/storage/.config/vsurround.conf` 中旧预设元组落盘迁移为新对应预设（保留 enable 与自定义值）。
   - **必须重新打入 dune-features 脚本** `/usr/lib/coreelec/vsurround-ctl.sh`（由 dune-features 包/镜像脚本安装流程处理）。
4. `scripts/smoke-test-dune`
   - R272 旧 `P_WIDTH=` token 同步为新值；新增 R279 门禁（执行主机 `run_host_tests.sh`）。
5. `packages/audio/alsa-plugins-vsurround/tests/{test_vsurround.c,run_host_tests.sh}`
   - 覆盖新默认值、30 ms 缓冲、旧预设迁移、自定义不迁移。
6. 文档：`docs/fix/R279_virtual_surround_effect_stronger.md`、`docs/wb-followup-R279.md`。
7. beta120 同时必须包含 R277（`kodi-135-r277-bdclose-worker-exit-hang.patch`，重编 `kodi.bin`）——详见 `docs/wb-followup-R277.md`，两项不能拆分到不同版本。

不改：`dune-control/default.py` 菜单逻辑与文案 ID、`kodi.service`（保持 R276 `TimeoutStopSec=15`）、`AML-AUGESOUND.conf` stock 隔离、`alsa.conf` 的 opt-in override 机制、内核/DHD。

## 构建后镜像必检

- `libasound_module_pcm_vsurround.so` 相对 beta119 SHA256 变化；宿主可用 `strings` 确认存在 `30.0` 相关配置不现实，改为检查源码/包构建日志与测试通过；镜像内 `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 与构建产物一致。
- `/usr/config/vsurround.conf.sample` 含 `width=2.00`、`ambience=0.70`、`decor_delay_ms=14.0`、`gain=0.90` 且 `enable=0`。
- `/usr/lib/coreelec/vsurround-ctl.sh` 含 `migrate_legacy_preset` 与 `P_WIDTH="1.50"`、`P_WIDTH="2.00"`、`P_AMB="1.00"`；可执行位保持。
- `smoke-test-dune` 全量通过（含 R279 门禁调用的 `run_host_tests.sh` 全 PASS）；`compile_check_all.sh` 补丁 34 个（R277）通过。
- `kodi.bin` 相对 beta119 SHA256 变化（R277 重编）。

## 真机验收清单（beta120，升级保留 /storage 旧配置场景）

1. 升级后先查（即使不手动改配置）：
   `/usr/lib/coreelec/vsurround-ctl.sh status` → `vsurround-preset: standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`；
   `/storage/.config/vsurround.conf` 中旧 `1.45/0.30/0.35/0.95` 已被迁移为新 `2.00/0.70/14.0/0.90`，`enable` 保持原值。
2. 当前真机 beta119 测试遗留 `enable=0/override absent`，验收时执行 `vsurround-ctl.sh on --restart`，Kodi 应干净重启（R277 验证同做）。
3. 播放 2.0 PCM（`/proc/asound/card0/pcm0p/sub0/hw_params` 为 S16_LE 2ch 48000 RUNNING，maps 含插件）并 A/B 切换 开/关/轻/标准/强：标准应明显宽于 beta119，对白居中；无爆音削波、无 Kodi 崩溃/挂死。
4. 自定义配置（非旧预设精确元组）升级后保持不变；`light/standard/strong` 菜单显示与实际 status 一致。
5. `dune-selftest.sh` FAIL=0、无 `kodi_crash.log`、`systemctl --failed` 为空；R277 的蓝光 ISO 播放后切换虚拟环绕不再 SIGKILL（见 R277 验收清单）。
