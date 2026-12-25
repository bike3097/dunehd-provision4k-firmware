# WB 交接：R243 / beta93 Kodi 音量曲线修复（并入未构建 beta93）

目标版本：`1.0.1R1beta93`（不新开 beta94）
版本变化：Kodi 内置补丁 **23 → 24**（新增 `kodi-123-r243-volume-curve.patch`）；`skin.bluray 2.0.0~rc171`、`script.dune-control 1.0.16`、`dune-features 1.0.11`、`dune-selftest v6.3`、`plugin.video.filteredmovies 1.6.7 + 0009` 均不变。

## 一、必做构建项

1. **重新编译 `kodi.bin`**（唯一需重编的镜像组件）：
   - 补丁序列：`101.50 → 102 → … → 122 → 123 → dovi-cmv40-compat`（共 24 个）。
   - 补丁 123 仅修改 `xbmc/cores/AudioEngine/Utils/AEUtil.h`：`PercentToGain()`/`GainToPercent()` 从 60dB 线性改为平方律 `40*log10(level)`（50%=-12.04dB，100%=0dB，0%=-60dB 静音）。
   - 不新增设置项、不迁移 `guisettings.xml` 的 `fvolumelevel`；不修改皮肤/插件/脚本/内核/DTB。
2. 皮肤 `skin.bluray 2.0.0~rc171` 与 `script.dune-control 1.0.16` 沿用 R242 产物；确认镜像内仍为 R242 版本（勿回退）。
3. 核对 `/etc/release-notes` 首行为：`DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta93（皮肤 2.0.0~rc171，dune-control 1.0.16，dune-features 1.0.11，dune-selftest v6.3）`（首行不含补丁计数）。
4. 若 WB 用 `compile_check_all.sh` 门禁：应显示「二十四个内置补丁」「二十四补丁全量编译检查」，`P_R243` 在 `P_R238` 后、`P_CMV40` 前，`--patch "$P_R243"` 纳入 `compile_check.py`。

## 二、构建后静态核对（镜像内）

- 补丁目录 24 个 `.patch`，`kodi-123-r243-volume-curve.patch` 存在；`kodi.bin` 对应源码 `xbmc/cores/AudioEngine/Utils/AEUtil.h` 含 `40.0f * std::log10(level)` 与 `std::pow(10.0f, clamped / 40.0f)`，无旧 `(value - 1)*db_range`。
- `skin.bluray` 仍 `2.0.0~rc171`、`DialogVolumeBar.xml` 仍 `$INFO[Player.VolumePercent]%`；`dune-control` 仍 `1.0.16`。
- `compile_check_all.sh` 输出/日志包含 `P_R243`、二十四个补丁；补丁应用无 `.rej/.orig`。

## 三、真机验收清单（WB 构建后）

1. **主问题验证**：电视音量保持 33，播放任意有声片源（先测普通立体声 MKV，再测直通/多声道）：
   - CoreELEC 音量 50%：应清晰可闻（旧版需 >50 才有声）；40% 可听到较轻声音；25% 为可辨识的小声；10% 很轻但可闻；0% 静音。
   - CoreELEC 音量 100%：最大响度与旧版 100% 一致，无破音/失真；50% 不出现音量突变或卡顿。
   - 音量条 OSD 仍显示 0–100%，静音显示 0%，步进仍为约 5%（volumesteps=20）。
2. **dB 显示一致性**：播放中音频设置页/`Player.Volume`（若可见）50% 约 -12.0dB、25% 约 -24.1dB、100% 约 0.0dB。
3. **持久化**：设置到 40% 或 50% 后重启，音量百分比保持；不出现无声/爆音。
4. **回归**：HDMI 直通（AC3/EAC3/DTS/TrueHD）、多声道下混、ISO/MKV/STRM/Emby 播放声音正常；`kodi.log` 无新增 `audio`/`ActiveAE` ERROR 或异常，解码硬解状态不变。
5. **日志检查**：如仍觉得 50% 音量偏低或偏高，请回传实际电视音量、CoreELEC 百分比及 `kodi.log` 中 ActiveAE 音量相关行（如开启 audiology 调试），便于按公式系数微调；不要在未确认前改动驱动/ALSA 增益。