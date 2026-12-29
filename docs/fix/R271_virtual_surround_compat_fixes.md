# R271 虚拟环绕声道兼容性与控制脚本收尾修复

基于 beta115（R270，构建提交 `7b5903f32c`）回执复核后的增量修复。beta115 回执无失败项，镜像内插件、控制脚本、覆盖配置与哈希均核对一致；但真机仍未验收，复核实现发现开启插件后可能缩窄原 ALSA 设备能力、以及控制脚本若干边界问题，本轮修复并补测。

## 1. 修复项

### 1.1 插件声道范围由 2..8 放宽为 1..8（单声道逐字节直通）

此前 `pcm_vsurround.c` 把 extplug 的客户端/从设备声道约束都设为 `2..8`。若 Kodi 或其它 ALSA 客户端以 1.0 单声道打开 `pcm.hdmi` / `pcm.surround71`（stock 链路可接受），开启虚拟环绕覆盖后会被插件拒绝，反而造成原本可播放的音频打不开。现改为：

- 约束 `1..8`（`snd_pcm_extplug_set_param_minmax` / `set_slave_param_minmax` 均为 1,8）；
- 仍只对 **2 声道** 做 DSP；1 声道与 3..8 声道在 `vsurround_transfer` 中逐字节 `snd_pcm_areas_copy` 直通；
- chmap 查询/返回补 1 声道 `SND_CHMAP_MONO`（1..8 全覆盖），避免 1 声道 chmap 越界；
- 新增 `test_plugin_load.c` 的 1 声道 S16_LE 打开/写入用例。

### 1.2 控制脚本边界修复与诊断增强

`vsurround-ctl.sh` 修复以下问题：

1. `current_enable()` 解析 `enable=1 # 注释` 时原先把整段 `1 # 注释` 当作值并回退为 off，导致菜单/状态误判；现先剥离 `#` 后注释再比较。
2. `set key=value` 用法原写作支持 `[--restart]` 但实际要求恰好 2 个参数；现真正支持 `set key=value [--restart]`（数值/开关改动后可立即重启 Kodi）。
3. `set enable=1` 在覆盖文件已复制但配置写入失败时原不回滚；现删除覆盖文件并报错，保持 stock ALSA 生效。
4. `reset` 补 `mkdir -p` 配置目录并对复制/写入失败返回非 0；`set` 数值参数校验（拒绝 `1.2.3` 等非法格式）。
5. `status` 增加第二行诊断：
   `vsurround-kodi: device=<Kodi 当前 audiooutput.audiodevice> covered=<yes|no|unknown>`
   从 `/storage/.kodi/userdata/guisettings.xml` 读取（可用 `VSURROUND_KODI_GUI` 覆盖路径测试）；`ALSA:hdmi:*` / `ALSA:surround71:*` 判定 covered=yes，提示当前 Kodi 输出设备是否被覆盖模板拦截（若用户手动改成 `ALSA:default` 等则 covered=no，开启也不会生效）。第一行 `vsurround: on/off (...)` 格式保持不变，菜单解析不受影响。

### 1.3 端到端效果回归覆盖三种 Kodi 可用格式

`test_plugin_effect.c` 扩展为按参数生成 S16_LE / S32_LE / FLOAT_LE 的确定性 440Hz 立体声样本；`run_host_tests.sh` 对三种格式分别用 ALSA `type file` 从设备验证：

- `enable=0`：输出与输入 raw 逐字节一致（真旁路）；
- `enable=1`：输出非空且与输入 raw 不同（真实 ALSA 插件链路中 DSP 生效）。

## 2. 复核 beta115 回执

- 回执无 FAIL；本地 `vsurround-ctl.sh` SHA256 `0b7b89cd...`、`vsurround-asound.conf` SHA256 `5c2ff850...` 与 beta115 镜像一致（本轮修改后脚本哈希更新，待下一版构建核对）。
- 镜像内插件为 ELF 32-bit ARM EABI5、`libasound`/`aplay` 1.2.11、`AML-AUGESOUND.conf` 保持 stock、默认 `/usr/config` 仅有样例配置；真机第 39/40 条仍待回填。
- 本轮未改内核、Kodi、DTB、ALSA 库/覆盖模板/菜单字符串，仅重编 `alsa-plugins-vsurround`、`dune-features`（脚本）并升版打包。

## 3. 验证结果（主机）

- `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`：core ASan/UBSan、插件加载（S16/S32/FLOAT 2ch、1ch、6ch）、ALSA file 效果（S16/S32/FLOAT：旁路逐字节一致 + 开启输出不同）、覆盖配置解析、控制脚本状态转换/重启调度/设备诊断全部 PASS。
- `sh scripts/smoke-test-dune`：新增 R271 门禁，全量 PASS（源码树镜像级判据 SKIP）。
- `bash scripts/lint.sh -v`：FAIL=0。
