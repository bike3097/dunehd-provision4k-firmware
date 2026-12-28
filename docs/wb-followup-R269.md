# R269 TV 立体声虚拟环绕原型 WB 构建交接

- 目标版本：建议 `1.0.1R1beta114`（beta113 已发布；本轮含 ALSA 配置补丁、新插件包、按需覆盖配置与菜单入口）
- 分支：`coreelec-21-cpm`
- 影响范围：
  - `packages/audio/alsa-lib/patches/alsa-lib-asound.conf_configdir.patch` 增加可选文件 `/storage/.config/vsurround-asound.conf` 到顶层加载列表（原 hook `errors false`，文件不存在时无影响）→ **需要重编 alsa-lib 1.2.11**；
  - 新增包 `alsa-plugins-vsurround`（`.so`、默认样例配置、可选覆盖模板 `/usr/share/vsurround/vsurround-asound.conf`）；
  - `dune-features` 安装新版 `vsurround-ctl.sh`；`dune-control` 音频菜单新增虚拟环绕开关（中英字符串 30520–30523）；
  - **`AML-AUGESOUND.conf` 保持 stock，不改默认 ALSA 链路**；默认启动不加载插件，不改变 Kodi 音频设备名/提示/透传；内核 4.9.269、DTB、`dhdpci.ko`、Kodi 不变；`libasound`/`aplay` 仍为 1.2.11。

## 1. 刷入安全设计（必须按此核对）

- 默认启动时 `/storage/.config/vsurround-asound.conf` 不存在，alsa.conf hook 中 `errors false` 忽略缺失文件；Kodi 走 stock `pcm.hdmi`/`pcm.surround71`/`pcm.iec958`，**不加载 `libasound_module_pcm_vsurround.so`**，所以即使插件/覆盖模板异常也不会影响开机、主界面和默认音频。
- 只有用户执行 `vsurround-ctl.sh on`（或菜单开启，自动带 `--restart`）才复制模板到 `/storage/.config/vsurround-asound.conf`；`off` 删除它并写 `enable=0`；Kodi 重启后恢复 stock。
- 覆盖模板保留 stock `pcm.hdmi` / `pcm.surround71` 的 `@args`、slave 引用和 `hint` 描述（Kodi 设备名/枚举不变）；`pcm.iec958` 未覆盖，透传不受影响。
- 插件 `enable=0`、非 2 声道、未知格式、通道不一致时全部 fail-safe 直通；extplug 的 FORMAT/CHANNELS 已与从设备联动（`set_param_link`），避免 S32/FLOAT 协商不一致导致写入卡死。

## 2. 构建前核对

1. 拉取 `coreelec-21-cpm` 最新提交，确认：
   - `alsa-lib` 补丁含 `"/storage/.config/vsurround-asound.conf"`，且在干净 1.2.11 源码 `--fuzz=0` 可应用；
   - `options` 的 `ADDITIONAL_PACKAGES` 包含 `alsa-plugins-vsurround`；
   - `AML-AUGESOUND.conf` 不含 `vsurround`（保持 stock）；
   - `packages/audio/alsa-plugins-vsurround/package.mk` 含 `-DPIC`、`-fPIC -shared`、安装 `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 与 `/usr/share/vsurround/vsurround-asound.conf`；
   - `vsurround-ctl.sh` 可执行；`dune-control` 字符串含 30520–30523 且菜单调用带 `--restart`。
2. 按发布流程升 `DUNE_RELEASE_TAG`（建议 beta114）、生成 `release-notes-1.0.1R1beta114` 并同步 README/smoke 当前版本断言。顺手修正 beta113 对外文案冲突：`release-notes-1.0.1R1beta113` 第 4 条“beta112 已发布包不变”与 beta112 已撤下 404 不一致，beta114 发布说明应写“beta112 已撤下勿用 / beta113 为当前稳定回退版”。

## 3. 构建（WB 命令）

```bash
scripts/clean alsa-lib
scripts/clean alsa-plugins-vsurround
scripts/clean dune-features
scripts/clean dune-control
PROJECT=Amlogic-ce DEVICE=Amlogic-ng ARCH=arm make image
# 或 WB 流程：scripts/image release + scripts/image mkimage
```

注意事项：

- `alsa-lib` 因配置补丁变化必须重编/清旧包安装目录，确认镜像是 1.2.11 且补丁生效；不要误升级到 1.2.16.x。
- `alsa-plugins-vsurround` 是新增本地源码包（`PKG_URL=""`）；若增量缓存未发现新包，清包目录后重跑 `make image`。
- 插件必须带 `-DPIC`；核对 `nm -D` 无 `U snd_dlsym_start`。
- 测试脚本若在构建机运行：`sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`（有主机 ALSA 头则 core+插件加载均 PASS；无头则插件段 SKIP 但 core 段须 PASS）。

## 4. 构建产物必检项

解包 `target/SYSTEM`：

1. `/usr/share/alsa/alsa.conf`（或镜像内 alsa 配置）的加载文件列表包含 `/storage/.config/vsurround-asound.conf`；`/usr/share/alsa/cards/AML-AUGESOUND.conf` **不含** `vsurround`。
2. `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 存在、ELF aarch64、`nm -D` 无 `U snd_dlsym_start`，`strings` 含 `Virtual Surround (TV stereo)`。
3. `/usr/share/vsurround/vsurround-asound.conf` 存在，含 `pcm.!hdmi`、`pcm.!surround71` 各一处 `type vsurround`、无 `pcm.!iec958`；`/usr/config/vsurround.conf.sample` 含 `enable=0`。
4. **`/storage` 首次初始化路径**：`/usr/config` 下**不得**出现 `vsurround-asound.conf`（否则会被 userconfig-setup 自动复制到 `/storage/.config/` 导致默认启用）；只允许 `vsurround.conf.sample`。
5. `/usr/lib/coreelec/vsurround-ctl.sh` 存在可执行；`/usr/share/kodi/addons/script.dune-control/default.py` 含 `_pick_vsurround` 与 `--restart`；中英 `strings.po` 含 30520–30523。
6. 记录 `libasound_module_pcm_vsurround.so`、`vsurround-ctl.sh`、`vsurround-asound.conf`、`alsa.conf` 的 SHA256；确认 `libasound.so.2.0.0`/`aplay` 仍为 1.2.11，`dhdpci.ko` 仍为 `06bc2202…6ffbae`，`Image.lzo` 与 beta113 一致。

## 5. 真机验收（刷 beta114 后）

1. **默认启动安全（最高优先级）**：不创建 `/storage/.config/vsurround-asound.conf`，冷启动 + 重启 3 次：
   - 能正常进入 Kodi 主界面；
   - Kodi 播放立体声视频/HDMI 音频正常，`aplay --version` 为 1.2.11；
   - `/usr/lib/coreelec/vsurround-ctl.sh status` 输出 `off ... override absent`；
   - `dmesg`/`kodi.log` 无新增 ALSA 报错。
2. **菜单开启/重启**：`插件/程序 → DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）` 选开启 → 约 1s 后 Kodi 自动重启回主界面 → `status` 变 `on ... override present` → 播放立体声歌曲/对白片段，声场更宽、人声居中、低音不轰、无破音/卡顿。
3. **关闭恢复**：菜单选关闭 → Kodi 自动重启 → `status` 为 `off ... override absent`，听感恢复原样；确认 `/storage/.config/vsurround-asound.conf` 已删除。
4. **透传/多声道**：若电视/功放支持 AC3/DTS/TrueHD，确认源码透传仍正常；多声道 PCM 不被插件降成 2 声道。
5. **稳定性**：开启状态连续播放 10 分钟、暂停/恢复、切音轨、切分辨率、重启 3 次，`dmesg`/`kodi.log` 无 ALSA 插件报错、无 `snd_pcm_writei` 持续错误、无重启。
6. **异常回退**：若开启后异常，菜单关闭或 SSH `vsurround-ctl.sh off --restart`；若无法操作，删除 `/storage/.config/vsurround-asound.conf` 并重启即恢复 stock；若默认启动也异常，按 R268 方式回传 `dmesg`/`kodi.log`/`boot-trace`。

## 6. 待观察/后续

- 先按默认参数（`width=1.45, ambience=0.30, bass_mono_hz=180, decor_delay_ms=0.35, gain=0.95`）验收；听感反馈后再调预设。
- 后续可考虑加 XTC（串扰抵消）高级档，但电视扬声器间距小、甜点区窄，本轮不默认开启。
- 若后续重试 ALSA 1.2.16.x，先单独隔离 `soundconfig`，再重测虚拟环绕；当前保持 1.2.11。
