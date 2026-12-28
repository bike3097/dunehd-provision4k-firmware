# R269 TV 立体声虚拟环绕原型 WB 构建交接

- 目标版本：建议 `1.0.1R1beta114`（beta113 已发布；本轮新增包 + ALSA 配置 + 菜单入口）
- 分支：`coreelec-21-cpm`
- 影响范围：
  - 新增包 `alsa-plugins-vsurround`（用户态 ALSA PCM 插件 `.so` + `/usr/config/vsurround.conf.sample`）；
  - `projects/Amlogic-ce/filesystem/usr/share/alsa/cards/AML-AUGESOUND.conf` 的 `hdmi.0` 与 `surround71.0` 链路插入 `vsurround`（`iec958.0` 未动）；
  - `dune-features` 安装 `vsurround-ctl.sh`；`dune-control` 音频菜单新增虚拟环绕开关（中英字符串 30520–30523）；
  - 内核 4.9.269、DTB、`dhdpci.ko`、Kodi 不变；ALSA 仍为 1.2.11（beta113 回退状态）。

## 1. 构建前核对

1. 拉取 `coreelec-21-cpm` 最新提交，确认：
   - `projects/Amlogic-ce/devices/Amlogic-ng/options` 的 `ADDITIONAL_PACKAGES` 包含 `alsa-plugins-vsurround`；
   - `packages/audio/alsa-plugins-vsurround/package.mk` 存在，含 `PKG_URL=""`、`PKG_DEPENDS_TARGET="toolchain alsa-lib"`、`-DPIC`、`-fPIC -shared`、`libasound_module_pcm_vsurround.so`；
   - `AML-AUGESOUND.conf` 中 `hdmi.0` / `surround71.0` 各有一处 `type vsurround`，`iec958.0` 无 `vsurround`；
   - `vsurround-ctl.sh` 可执行；`dune-control` 字符串含 30520–30523。
2. 按发布流程升 `DUNE_RELEASE_TAG`（建议 beta114）、生成 `release-notes-1.0.1R1beta114` 并同步 README/smoke 当前版本断言。顺手修正 beta113 对外文案：`release-notes-1.0.1R1beta113` 第 4 条“beta112 已发布包不变”与 beta112 已撤下 404 冲突，beta114 发布说明应写“beta112 已撤下勿用 / beta113 为当前稳定回退版”。
3. 重新编译 `alsa-plugins-vsurround`（新包）与 `dune-features` / `dune-control`（脚本与菜单改动），其余按增量编译。

## 2. 构建（WB 命令）

```bash
scripts/clean alsa-plugins-vsurround
PROJECT=Amlogic-ce DEVICE=Amlogic-ng ARCH=arm make image
# 或 WB 流程：scripts/image release + scripts/image mkimage
```

注意事项：

- `alsa-plugins-vsurround` 是新增本地源码包（`PKG_URL=""`）；确保 build 系统调用 `make_target`/`makeinstall_target`，且 `${CC}` 能读到 sysroot 中的 `alsa-lib` 头与库。若增量缓存未发现新包，清一次包目录后重跑 `make image`。
- 插件必须带 `-DPIC`；否则模块会 `U snd_dlsym_start` 导致加载失败。核对 `nm -D` 无该未定义符号。
- 不要在 `dune-features` 里手工改 `vsurround-ctl.sh` 权限；`package.mk` 的 `chmod 755 "${DEST}"/*.sh` 已覆盖。

## 3. 构建产物必检项

解包 `target/SYSTEM`：

1. `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 存在、ELF aarch64、`nm -D` 无 `snd_dlsym_start` 未定义符号，`strings` 含 `Virtual Surround (TV stereo)`、`vsurround`。
2. `/usr/config/vsurround.conf.sample` 存在且 `enable=0`。
3. `/usr/share/alsa/cards/AML-AUGESOUND.conf`：`hdmi.0`、`surround71.0` 均有 `type vsurround`；`iec958.0` 无；slave 层级保持 `vsurround -> hooks/plug -> hw`。
4. `/usr/lib/coreelec/vsurround-ctl.sh` 存在可执行；`/usr/share/kodi/addons/script.dune-control/default.py` 含 `_pick_vsurround` 与 `vsurround-ctl.sh` 映射；中英 `strings.po` 含 30520–30523。
5. 记录 `libasound_module_pcm_vsurround.so`、`vsurround-ctl.sh`、`AML-AUGESOUND.conf` 的 SHA256；确认 `libasound.so.2.0.0`/`aplay` 仍为 1.2.11，`dhdpci.ko` 仍为 `06bc2202…6ffbae`，`Image.lzo` 与 beta113 一致。
6. 运行 `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`（WB 构建机若有主机 `libasound2-dev` 头文件可执行，预期 `vsurround host tests: all PASS`；无主机 ALSA 头会 SKIP 插件段，但 core 单测仍需 PASS）。

## 4. 真机验收（刷 beta114 后）

1. **默认旁路**：不创建 `/storage/.config/vsurround.conf`，Kodi 播放普通立体声/HDR 视频、HDMI 音频与之前一致，无报错；
   - `ls -l /usr/lib/alsa/libasound_module_pcm_vsurround.so` 存在；
   - `/usr/lib/coreelec/vsurround-ctl.sh status` 输出 `off`。
2. **开启与听感**：
   - Kodi `插件/程序 → DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）` 选开启（或 `/usr/lib/coreelec/vsurround-ctl.sh on`），重启 Kodi/重新起播；
   - 用熟悉的立体声歌曲、对白电影片段、声场测试视频对比：声场更宽/包围感增强，人声不跑偏、低音不轰、无破音/卡顿/爆音；
   - 若效果不合适，用 `vsurround-ctl.sh set width=1.3 ambience=0.2` 等调参并记录；`off` 应恢复逐字节旁路。
3. **透传不受影响**：切 AC3/DTS/TrueHD 音轨（若电视/功放支持透传）确认仍走 `iec958`，声音/点亮格式灯正常；多声道 PCM（若配置 5.1/7.1）不应被插件降成 2 声道。
4. **稳定性**：连续播放 10 分钟、暂停/恢复、切音轨、切分辨率、重启 3 次，`dmesg`/`kodi.log` 无 ALSA 插件报错、无 `snd_pcm_writei` 持续错误、无重启。
5. **回退**：若开启后异常，先 `vsurround-ctl.sh off` 重启 Kodi；若默认旁路也影响播放，记录 `kodi.log` 与 `dmesg` 并回退 `AML-AUGESOUND.conf` 包装与包注册。

## 5. 待观察/后续

- 真机实际听感与电视扬声器摆放相关，先以默认参数（`width=1.45, ambience=0.30, bass_mono_hz=180, decor_delay_ms=0.35, gain=0.95`）验收，后续根据反馈再调预设/增加参数。
- 该原型仅处理 PCM 2.0；真正的 5.1 虚拟环绕/HRTF 需要更复杂的外放串扰抵消与内容分轨，本轮不承诺。
- 若后续重试 ALSA 1.2.16.x，先单独隔离 `soundconfig`，再重测虚拟环绕；当前保持 1.2.11。