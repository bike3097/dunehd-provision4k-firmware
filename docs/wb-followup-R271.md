# R271 虚拟环绕声道兼容性与控制脚本修复 WB 构建交接（beta115 回执后续）

- 目标版本：建议 `1.0.1R1beta116`（beta115 已发布且回执无失败项；beta113 仍为稳定回退版）
- 分支：`coreelec-21-cpm`
- 改动范围：
  - `packages/audio/alsa-plugins-vsurround/src/pcm_vsurround.c`：声道约束 2..8 → **1..8**，1 声道逐字节直通，chmap 增加 `SND_CHMAP_MONO`；
  - `packages/audio/alsa-plugins-vsurround/src/vsurround_core.c`：**未改**（R270 NaN/Inf 修复已包含）；
  - `packages/audio/alsa-plugins-vsurround/tests/test_plugin_effect.c`：支持 S16/S32/FLOAT 三种格式参数；`run_host_tests.sh` 三种格式均跑 ALSA `type file` 效果对比（旁路逐字节一致 + 开启输出不同）；`test_plugin_load.c` 加 1ch 用例；
  - `packages/addons/script/dune-features/scripts/vsurround-ctl.sh`：`enable=1 #注释` 解析、`set key=value [--restart]`、数值校验、`set enable=1` 写失败回滚、`reset` 建目录/错误码、`status` 增加 `vsurround-kodi: device=... covered=...` 诊断；
  - `scripts/smoke-test-dune`：新增 R271 门禁；文档 `docs/fix/R271_virtual_surround_compat_fixes.md`、本文件。
- 构建方式：`ARCH=arm`（32-bit ARM 用户态）；只需 `scripts/clean alsa-plugins-vsurround dune-features` 后增量 `make image`；`alsa-lib` 补丁、覆盖模板、菜单/字符串、Kodi、内核均未改。
- 版本号/发布说明/README/smoke 版本断言按 WB 流程升 `1.0.1R1beta116`。

## 构建产物必检项（beta116）

1. `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 存在，`file` 为 ELF 32-bit ARM EABI5，`nm -D` 无 `U snd_dlsym_start`，`strings` 含 `Virtual Surround (TV stereo)`。
2. `/usr/lib/coreelec/vsurround-ctl.sh` 可执行；含 `pidof kodi.bin`、`kodi_device_status`、`valid_number`、`set key=value [--restart]` 用法，不含 `systemctl is-active --quiet kodi.service`；记录新 SHA256。
3. `/usr/share/vsurround/vsurround-asound.conf`、`/usr/share/alsa/alsa.conf`、`AML-AUGESOUND.conf`（stock 不含 vsurround）、`/usr/config` 仅样例配置：与 beta115 一致；`dune-control/default.py`/中英 `strings.po` 30520–30523 与 beta115 一致；`libasound`/`aplay` 1.2.11；`Image.lzo`/`dhdpci.ko`/`kodi.bin` 不变。
4. 镜像内或无镜像时在源码树运行 `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` 全 PASS；`scripts/smoke-test-dune`、`scripts/lint.sh -v` 全绿。

## 真机验收（beta116，沿用 beta115 第 40 条 + 本轮新增点）

1. 默认启动安全：未创建 `/storage/.config/vsurround-asound.conf`，冷启动/重启 3 次正常进主界面，`status` 为 `off ... override absent`，`aplay --version` 1.2.11。
2. 菜单开启：`DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）` → 约 1s 后 Kodi 自动重启回主界面 → `status` 第一行 `vsurround: on ...`，第二行 `vsurround-kodi: device=... covered=yes`（若 covered=no 说明 Kodi 音频输出设备不是 hdmi/surround71，需要先切回自愈默认设备，否则覆盖不会拦截）；同一立体声曲目开启前后声场可辨变宽、人声居中、低音不轰、无破音。
3. 关闭：菜单关闭 → Kodi 自动重启 → `status` 为 off、覆盖文件删除、听感恢复。
4. 单声道/多声道/透传：若片源为 1.0 单声道或 5.1/7.1 PCM，开启后仍能正常播放且不被降声道；AC3/DTS/TrueHD 源码透传正常。
5. 稳定性：开启状态连续播放 10 分钟、暂停/恢复、切音轨、切分辨率、重启 3 次，`dmesg`/`kodi.log` 无 ALSA 插件报错、无 `snd_pcm_writei` 持续错误、无重启。
6. 异常回退：菜单关闭、SSH `vsurround-ctl.sh off --restart`，或删除 `/storage/.config/vsurround-asound.conf` 后重启；若默认启动异常按 R268 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。
7. 真机回归矩阵第 39/40 条按实际结果回填，未测不冒充完成。
