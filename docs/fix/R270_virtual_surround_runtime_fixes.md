# R270 虚拟环绕运行时可靠性修复与端到端效果回归

基于 beta114（R269，构建提交 `d0accdd382`）回执复核后的增量修复。beta114 回执本身无失败项，但复核实现时发现三个会在真机上导致“菜单开了却没生效 / 配置异常无声 / 只验证了能加载没验证输出变化”的隐患，本轮一并修复并补测试。

## 1. 修复项

### 1.1 菜单开启后 Kodi 自动重启判断改为 `pidof kodi.bin`

`vsurround-ctl.sh` 的 `restart_kodi()` 原来用 `systemctl is-active --quiet kodi.service` 判断 Kodi 是否运行；从 Kodi 插件进程内调用时，systemd/D-Bus 查询存在假阴性可能，会导致脚本打印“Kodi is not running; change applies on next Kodi start”，实际上没有安排重启，用户看到菜单已开启但当前播放仍是旧进程（stock 链路），表现为“开启虚拟环绕没效果”。

现改为与 boot-trace 相同的 `pidof kodi.bin` 判断：Kodi 在运行就延迟 1 秒执行 `systemctl restart kodi.service`；未运行则提示下次启动生效；`systemctl` 缺失时明确提示手动重启。新增模拟 `pidof`/`systemctl`/`sleep` 的主机测试覆盖两条路径。

### 1.2 配置解析拒绝 NaN / Inf / 非法浮点

`vsurround_core.c` 的 `strtof(val, NULL)` 对 `width=nan`、`gain=inf`、`bass_mono_hz=abc` 等非法值不做校验；一旦进入 DSP 会传播 NaN 导致整段输出静音或异常。现统一通过 `parse_float()` 校验完整字符串且必须 `isfinite()`，非法值直接忽略并保留默认值；`test_vsurround.c` 增加 NaN/Inf/文本/尾随垃圾用例。

### 1.3 新增 ALSA `type file` 从设备端到端效果测试

此前 `test_plugin_load.c` 只证明插件能打开并写入不报错，不能证明 DSP 真正改变样本。新增 `tests/test_plugin_effect.c` 与 `run_host_tests.sh` 用例：

- 通过 `pcm.vseffect`（`type vsurround`，slave 为 ALSA `type file` 写 raw PCM）写入确定性 440Hz 立体声 S16_LE 480 帧；
- `enable=0`：抓取输出与输入 raw **逐字节一致**（证明真旁路）；
- `enable=1`（`width=1.45, ambience=0.30`）：输出非空且与输入 raw **不同**（证明 DSP 在真实 ALSA 插件链路中确实生效）。

## 2. 验证结果（主机）

- `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`：core ASan/UBSan、插件加载、ALSA file 从设备效果（旁路逐字节一致 + 开启输出不同）、覆盖配置解析、控制脚本状态转换与 `--restart` 调度模拟全部 PASS。
- `sh scripts/smoke-test-dune`：新增 R270 门禁，全量 PASS（源码树计 SKIP 为镜像级判据）。
- `bash scripts/lint.sh -v`：FAIL=0。

## 3. 对 beta114 回执的复核结论

- 回执无 FAIL；本地 `vsurround-ctl.sh`、`vsurround-asound.conf` 的 SHA256 与回执记录的 beta114 镜像一致（旧版）。
- 回执确认镜像内插件为 **32-bit ARM EABI5**（`ARCH=arm` 用户态），与 Amlogic-ng 目标一致；R269 交接文档第 4 节曾误写 aarch64，以回执/实际构建架构为准，本轮 R270 交接已更正。
- 回执声明真机验收未执行，回归矩阵第 39/40 条仍待真机回填；本轮产物需 WB 构建 beta115 后按 R270 交接验收。
