# R243：Kodi 音量曲线修复（电视音量 33 时 CoreELEC 需 >50 才有声）

日期：2026-12-25
基线：`59cf5bdcbd`（R242，beta93 源码未 WB 构建）；本轮继续并入待构建 beta93，不新开 beta94
版本：固件 `1.0.1R1beta93`、`skin.bluray 2.0.0~rc171`（不变）、`script.dune-control 1.0.16`（不变）、Kodi 内置补丁 23 → 24（新增补丁 123，排在 122 后、dovi-cmv40 前）

## 一、用户反馈与根因

用户反馈：**电视音量 33，CoreELEC 音量 50 以上才有声音**。

根因不是电视、HDMI 或 Amlogic 驱动，而是上游 Kodi 的音量百分比曲线：

- `CApplicationVolumeHandling::GetVolumePercent()` 直接返回内部音量比例 `m_volumeLevel*100`，OSD 显示 0–100%。
- `CAEUtil::PercentToGain(value)` 原实现 `return (value - 1) * 60.0f`：把 0–100% 线性映射到 **-60dB..0dB**。因此：
  - 50% = **-30dB**（幅度 0.0316，约 3.2%）；
  - 40% = -36dB，33% = -40.2dB，25% = -45dB，均几乎不可闻；
  - 55% = -27dB 起才在电视音量 33 下勉强可闻，与用户现象一致。
- ALSA sink 默认 `HasVolume()` 为 false、`SetVolume` 为空，音量实际由 `ActiveAE` 的软件 `Deamplify`（`GainToScale(PercentToGain(m_volume))`）执行，不存在硬件混音器与软件音量叠加问题。
- 补丁 108 只修正 OSD 显示为 `Player.VolumePercent`（0–100 线性整数），未改变内部 60dB 线性 dB 曲线。

## 二、修复方案

新增 Kodi 补丁 123：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-123-r243-volume-curve.patch`（1 个文件，`xbmc/cores/AudioEngine/Utils/AEUtil.h`，+17/-9 行）。

将音量百分比改为**平方律（square-law）幅度衰减**：

\[
\text{level}=\mathrm{clamp}(value,0,1),\quad
\text{gain}_{\text{dB}}=\max(-60,\;40\log_{10}(\text{level})),\quad
\text{amplitude}=\text{level}^{2}
\]

`GainToPercent(gain)` 改为逆运算 \(10^{gain/40}\)，输入 clamp 到 [-60,0] dB（-60dB 对应 0）。`PercentToGain(0)` 返回 -60dB，`GainToScale(-60)` 返回 0 实现静音；`PercentToGain(1)` 返回 0dB 保持满音量不变。

| CoreELEC 音量 | 旧增益 | 新增益 | 新/旧幅度倍数 | 听感变化 |
|---:|---:|---:|---:|---|
| 0% | -60.0 dB | -60.0 dB | 静音 | 不变 |
| 10% | -54.0 dB | -40.0 dB | 5.0× | 从几乎不可闻变为轻声可闻 |
| 25% | -45.0 dB | -24.1 dB | 11.2× | 低音量可用 |
| 50% | -30.0 dB | **-12.0 dB** | **7.9×** | 电视音量 33 下正常可闻（+18dB） |
| 75% | -15.0 dB | -5.0 dB | 3.2× | 接近正常聆听响度 |
| 100% | 0.0 dB | 0.0 dB | 1.0× | 满音量不变 |

连带一致性：

- `ActiveAE.cpp` 的 `GainToScale(PercentToGain(m_volume))` 自动使用新曲线，无需改音频引擎其他逻辑。
- 补丁 108 的 `Player.VolumePercent` 与皮肤 `DialogVolumeBar.xml` 仍显示 0–100%，无需改皮肤；`Player.Volume` dB 标签与音频设置页 `FormatPercentAsDecibel` 同步反映真实 dB（50% 显示 -12.0dB）。
- 持久化 `audio/fvolumelevel` 仍为 0..1 内部比例，无需迁移用户数据；升级后同一百分比会更响，用户可按听感调低百分比。默认 100% 时 0dB 不变。
- 未修改 ALSA/Amlogic 驱动、dune-control、皮肤、FilteredMovies、TinyPPI、dune-selftest。

## 三、改动文件

- 新增：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-123-r243-volume-curve.patch`
- 修改：`tools/emby-r146/compile_check_all.sh`（`P_R243` 纳入 24 补丁存在性/应用/编译检查与 --patch 列表）
- 修改：`scripts/smoke-test-dune`（补丁计数 23→24、新增 R243 烟测块调用 `tools/kodi-r243/test_volume_curve.py`）
- 新增：`tools/kodi-r243/test_volume_curve.py`
- 修改：`README.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta93`
- 文档：`docs/fix/R243_volume_curve.md`、`docs/wb-followup-R243.md`

## 四、验证结果

- 补丁 123 在干净 `emby-r168-base`（`AEUtil.h` 与 `kodi-dune` 基线 SHA256 一致）零 fuzz dry-run 应用通过；补丁序列 101.50→102→…→122→123→dovi 顺序由 `compile_check_all.sh` 保证（本机缺权威基线 tar 时脚本按既有口径 SKIP）。
- `python3 tools/kodi-r243/test_volume_curve.py`：从补丁抽取 `PercentToGain`/`GainToPercent` 原文生成 C++ harness，g++ `-std=c++17 -O2` 编译运行通过；断言 0/25/50/100% dB、50% 幅度 0.25 且 > 旧版 7.5 倍、1% 与 0% clamp 到 -60dB、0% 实际 scale=0、100% scale=1、全 0..100 单调、逆运算往返误差 <1e-4、越界 clamp；输出：
  `volume curve: 0%=-60.000dB 25%=-24.082dB 50%=-12.041dB (gain 0.250, old 0.032) 100%=0.000dB`。
- `compile_check_all.sh` 静态顺序断言：`P_R238 < P_R243 < P_CMV40`，P_R243 同时进入存在性、`patch -p1 --fuzz=0 --batch` 与 `--patch` 编译检查；补丁目录共 24 个。
- `bash scripts/lint.sh -v` 连续两轮 `FAIL=0 SKIP=1`（Python 49 个含 R243 测试，Shell/C/kdk 全 PASS，交叉 ASan 工具缺失 SKIP）；`bash scripts/smoke-test-dune` 连续两轮 `PASS=353 FAIL=0 SKIP=113`（R243 块 PASS）。完整记录见 `docs/fix/R243_checks_push_log.md`。

## 五、未验证项 / WB 真机验收

- 本机无完整 Kodi 交叉构建树与 FFmpeg 头文件，未编译完整 `kodi.bin`；需 WB 重编 `kodi.bin`（当前补丁序列 101.50→…→123→dovi-cmv40），皮肤 rc171、dune-control 1.0.16 无需重打。
- 真机验收口径：
  1. 电视音量保持 33，CoreELEC 音量依次调至 25/40/50/60/75/100：50% 应清晰可闻（不再需要 >50 才有声），100% 最大响度与旧版一致、无破音；音量条仍 0–100% 线性显示，静音为 0%。
  2. 音频设置页/`Player.Volume` dB 显示与听感一致（50% 约 -12.0dB）；重启后上次音量百分比保留。
  3. 回归 HDMI 直通/多声道/ISO/MKV/Emby 播放出声正常，无新增 `audio` ERROR/WARNING。
- 若用户电视/功放灵敏度差异导致 50% 过响或偏轻，可在补丁 123 里调整公式系数（当前平方律已较均衡）；本轮不引入用户可调曲线设置。