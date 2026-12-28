# R270 虚拟环绕运行时修复 WB 构建交接（beta114 回执后续）

- 目标版本：建议 `1.0.1R1beta115`（beta114 已发布且回执无失败项；本轮为 beta114 之后的增量修复，beta113 仍为稳定回退版）
- 分支：`coreelec-21-cpm`
- 改动范围（全部为 R269 虚拟环绕包的运行时修复与测试，不新增依赖、不改内核/Kodi/DTB/启动链路）：
  - `packages/addons/script/dune-features/scripts/vsurround-ctl.sh`：`restart_kodi()` 改用 `pidof kodi.bin` 判断 Kodi 运行，避免在 Kodi 插件内 `systemctl is-active` 假阴性导致不重启、开启后看似没效果；`systemctl` 缺失时明确提示手动重启；
  - `packages/audio/alsa-plugins-vsurround/src/vsurround_core.c`：配置浮点解析校验 `isfinite()`，忽略 NaN/Inf/非法数字，保留默认值；
  - `packages/audio/alsa-plugins-vsurround/tests/`：新增 `test_plugin_effect.c`（ALSA `type file` 从设备：`enable=0` 逐字节旁路、`enable=1` 输出与输入不同）；`run_host_tests.sh` 加入该效果测试、`--restart` 调度模拟；`test_vsurround.c` 加 NaN/Inf 用例；
  - `scripts/smoke-test-dune`：新增 R270 门禁；文档 `docs/fix/R270_virtual_surround_runtime_fixes.md`、本文件。
- 构建方式：与 beta114 相同，`ARCH=arm`（32-bit ARM 用户态）。只需重编 `alsa-plugins-vsurround`、`dune-features`（并重打包镜像）；`alsa-lib` 补丁与覆盖配置模板未变，如增量流程未触发清理可仅 `scripts/clean alsa-plugins-vsurround dune-features` 后 `make image`。若沿用 wb 现有全量发布流程亦可，不强求重编 alsa-lib。
- 版本号/发布说明/README/smoke 当前版本断言按 WB 流程升到 `1.0.1R1beta115`。注意 R269 交接文档中“ELF aarch64”为笔误；beta114 回执已核实实际为 **ELF 32-bit ARM EABI5**，beta115 请按 32-bit ARM 核对。

## 构建产物必检项（针对 beta115）

1. `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 存在，`file` 为 **ELF 32-bit ARM EABI5**，`nm -D` 无 `U snd_dlsym_start`。
2. `/usr/lib/coreelec/vsurround-ctl.sh` 可执行，含 `pidof kodi.bin`、不含 `systemctl is-active --quiet kodi.service`；记录 SHA256。
3. `/usr/share/vsurround/vsurround-asound.conf`、`/usr/share/alsa/alsa.conf` 与 beta114 一致（补丁/模板未改），`AML-AUGESOUND.conf` 保持不含 `vsurround`；`/usr/config` 下仍只有 `vsurround.conf.sample`，无覆盖模板。
4. `dune-control/default.py` 的 `_pick_vsurround`、中英 `strings.po` 30520–30523 与 beta114 一致；`libasound`/`aplay` 仍 1.2.11；`Image.lzo`/`dhdpci.ko`/Kodi 不变。
5. 镜像内（或构建机）可运行 `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` 时须全 PASS；至少确认 core/插件加载/效果测试无 FAIL。

## 真机验收（beta115，沿用 beta114 第 40 条，重点回归开启后立即生效）

1. 默认启动：能正常进主界面、声音正常；`vsurround-ctl.sh status` 为 off、override absent。
2. 菜单 `插件/程序 → DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）` 开启 → 约 1s 后 Kodi 确实重启回主界面（R270 修复点）→ `status` 为 on；播放同一首立体声歌曲对比，开启后声场应可辨变宽、人声仍居中、无破音。
3. 菜单关闭 → Kodi 自动重启 → `status` 为 off，听感恢复。
4. 开启状态连续播放/切换/重启稳定性、透传不受影响；异常时删除 `/storage/.config/vsurround-asound.conf` 或菜单关闭即可回 stock。
5. 真机结果回填回归矩阵第 39（beta113 启动稳定，若 beta115 未复测可沿用 beta114）/40 条；未测项继续标明未执行，不冒充。
