# R272 虚拟环绕覆盖检查/预设/自检完善 WB 构建交接（beta115 回执后续）

- 目标版本：建议 `1.0.1R1beta116`（beta115 已发布且回执无失败项；R271 + R272 均已推送源码，需与新 `dune-selftest v6.10` 一起打包）
- 分支：`coreelec-21-cpm`；合并提交以远端 `HEAD` 为准（R271 `d0607e3c00`，R272 为本次提交）
- 改动范围：
  - `packages/addons/script/dune-features/scripts/vsurround-ctl.sh`：开启前设备/声道覆盖检查（`covered=no` 拒绝并提示，未创建覆盖文件）、`status` 增加 `vsurround-kodi` + `vsurround-hint` + `vsurround-preset`、`preset light|standard|strong [--restart]` 查询/应用/`custom` 检测；
  - `packages/addons/script/dune-control/default.py`：音频菜单新增「虚拟环绕预设」入口 `_pick_vsurround_preset()`；中英 `strings.po` 新增 30524–30529；
  - `packages/audio/alsa-plugins-vsurround/config/vsurround.conf.sample`：补充预设参数与立体声试听说明（默认仍 `enable=0`，标准参数不变）；
  - `packages/addons/script/dune-features/scripts/dune-selftest.sh`：`SELFTEST_VER="6.10"`，新增 20t 虚拟环绕只读核验（插件/模板/刷入安全/alsa hook/AML stock/运行态/Kodi 设备与 2.0 声道），日志包补采虚拟环绕配置与 `vsurround-status.txt`；
  - 测试/门禁：`run_host_tests.sh` 新增覆盖拒绝、预设、诊断测试并调用 `tools/dune-control-r272/test_vsurround_menu.py`（离线 xbmc 桩驱动真实菜单函数，覆盖开启/关闭/当前/失败分支，含修复的 30529 格式化崩溃回归）；`scripts/smoke-test-dune` 同步 selftest 6.10 断言并新增 R272 门禁（含 selftest 20t 正负向 mock 运行与菜单桩测试执行）；`scripts/lint-scope.txt` 纳入新测试；`README.md` selftest 版本更新为 v6.10；
  - 未改：内核 4.9.269、DTB、`dhdpci.ko`、Kodi、`alsa-lib` 补丁、`vsurround-asound.conf` 覆盖模板、`vsurround_core.c`、插件格式/声道逻辑（R271 已改 1..8 声道直通）、`AML-AUGESOUND.conf` 保持 stock。
- 需要重编/重打包：`alsa-plugins-vsurround`（R271 改动）、`dune-features`（脚本+selftest v6.10）、`dune-control`（菜单字符串与 Python），重新打包镜像与发布说明/README/smoke 版本断言（beta116）。
- 当前问题（详见 `docs/fix/R272_virtual_surround_ux_selftest.md`）：
  1. beta115 真机验收（回归矩阵第 39/40 条）仍未执行；beta115 不含 R271（插件 1..8 声道兼容/脚本修复）与 R272；
  2. 真机需确认 Kodi `audiooutput.audiodevice` 为 `ALSA:hdmi:*` 或 `ALSA:surround71:*` 且 `audiooutput.channels=1`（2.0）；若为 `2`（2.1）等会被 R272 拒绝开启并提示，需先切回 Kodi 2.0/恢复音频自愈，或回传日志按 ADR 撤销条件调整；
  3. 真机听感（light/standard/strong 与立体声/单声道/多声道/透传）仍未验证，不得冒充完成。

## 构建产物必检项（beta116 回执请逐项记录）

1. `/etc/os-release` `VERSION="1.0.1R1beta116"`、`/etc/release-notes` 首行 beta116；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.10"`，含 `20t. R272 虚拟环绕配置与运行态只读核验`、`vsurround-status.txt`；记录其 SHA256。
2. `/usr/lib/alsa/libasound_module_pcm_vsurround.so`：ELF 32-bit ARM EABI5，`nm -D` 无 `U snd_dlsym_start`，`strings` 含 `Virtual Surround (TV stereo)`；R271 后应支持 1..8 声道（可用 `strings`/源码对照；回执记录新 SHA256）。
3. `/usr/lib/coreelec/vsurround-ctl.sh` 可执行，含 `pidof kodi.bin`、`check_can_enable`、`kodi_device_status`、`preset_values`、`vsurround-kodi: device=`、`vsurround-hint:`、`vsurround-preset:`、`无法开启虚拟环绕`；不含 `systemctl is-active --quiet kodi.service`；记录新 SHA256。
4. `/usr/share/kodi/addons/script.dune-control/default.py` 含 `_pick_vsurround_preset`、`L(30524)` 与 30525–30529 预设/提示字符串 ID；中英 `strings.po` 均含 30524–30529（各 6 项）；`menu_audio` 含 `L(30524)`；记录 Python SHA256。
5. `/usr/share/vsurround/vsurround-asound.conf` 与 beta115 一致（2 处 `type vsurround`、无 `pcm.!iec958`）；`/usr/share/alsa/alsa.conf` 含 `/storage/.config/vsurround-asound.conf`；`AML-AUGESOUND.conf` 0 处 `vsurround`；`/usr/config` 仅 `vsurround.conf.sample`（`enable=0`，含预设/试听注释），无 `vsurround-asound.conf`。
6. `libasound.so.2.0.0`/`aplay` 仍 1.2.11；`Image.lzo`、`dtb.img`、`dhdpci.ko`、`kodi.bin` 与 beta115 一致（记录 SHA256）。
7. 构建后门禁：镜像内或源码树 `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` 全 PASS；`scripts/smoke-test-dune`（含 R272 门禁/20t mock）、`scripts/lint.sh -v`、`compile_check` 全绿；回执中写明 `PASS/FAIL/SKIP` 数值与任何未执行项。

## 真机验收清单（beta116，刷入后逐项回填）

1. 版本与自检：确认 `1.0.1R1beta116`、`dune-selftest v6.10`；`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` → `FAIL=0`，20t 虚拟环绕项符合预期（默认应 PASS“运行态默认未启用 / stock 隔离”）。
2. 默认启动安全：不创建 `/storage/.config/vsurround-asound.conf`，冷启动/重启 3 次正常进 Kodi 主界面；`aplay --version` 1.2.11；`vsurround-ctl.sh status` 为 `off ... override absent`，`vsurround-kodi` 显示设备/`channels=2.0`。
3. 覆盖检查：`vsurround-ctl.sh status` 若 `covered=no`，菜单开启应失败并显示中文原因（设备不在覆盖范围 / 声道非 2.0），覆盖文件不得生成；按提示将 Kodi 输出设为 hdmi/surround71、声道 2.0（或恢复音频自愈）后 `covered=yes` 再开启。
4. 菜单开启与预设：开启后约 1s Kodi 自动重启回主界面，`status` 为 `on`、`covered=yes`、`preset=standard`；播放立体声音乐 A/B 对比可辨声场变宽、人声居中、低音不轰、无破音；菜单切换 light/standard/strong，各自生效（开启状态会自动重启），关闭后听感恢复、覆盖文件删除。
5. 多声道/透传：1.0 单声道、5.1/7.1 PCM 开启后仍正常播放且不被降声道（3..8 声道直通不处理虚拟环绕）；AC3/DTS/TrueHD 源码透传正常；开启时 `selftest` 20t 与 `status` 的 `channels=2.0` 提示一致。
6. 稳定性与启动：开启状态连续播放 10 分钟、暂停/恢复、切音轨、切分辨率、重启 3 次，无 ALSA 插件报错/`snd_pcm_writei` 持续错误/重启；冷启动 + 连续 5 次重启无约 9–10 秒硬复位，`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与早期 pstore。
7. 异常回退：菜单关闭、SSH `vsurround-ctl.sh off --restart`，或删除 `/storage/.config/vsurround-asound.conf` 后重启即恢复 stock；默认启动异常按 R268 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。
8. 回传：`dune-selftest v6.10` 日志包（含 `vsurround-status.txt`、`vsurround.conf`/覆盖文件（若存在）、`guisettings.xml`、boot-trace、dmesg、kodi.log）、问题截图；按实际结果回填回归矩阵第 39/40 条，未测项标明未执行。
