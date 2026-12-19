# R163-DV-L5-01 · DV L5 字幕信号修复验证与同区域排查记录

日期：2026-12-19
补丁：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-103-dv-l5-subtitle-signal-mode.patch`
状态：**修复完成并已进 beta67 产物；本地可验证项全部通过；真机播放观感待验收。**

---

## 一、修复内容

### 1.1 问题

DV（杜比视界）L5 模式下把字幕信号设为"始终信号"（mode=1）时，字幕信号
只在"当前帧恰好挂了 overlay"时才保持。两行字幕之间的空帧没有 overlay，
信号随之断开，表现为字幕一段一段地闪。

### 1.2 改动

| 位置 | 改动 |
|---|---|
| `xbmc/cores/VideoPlayer/VideoPlayer.h` | 新增 `bool IsSubtitleTrackEnabled() const override` |
| `xbmc/cores/VideoPlayer/VideoPlayer.cpp` | 实现 `CVideoPlayer::IsSubtitleTrackEnabled()`：DVD 导航流走 `GetSubtitleVisible()`，其余按 `m_content.m_subtitleIndex` 判是否有选中字幕轨，再取 `GetSubtitleVisible()` |
| `xbmc/cores/VideoPlayer/VideoRenderers/RenderManager.h` | `IRenderMsg` 增加 `virtual bool IsSubtitleTrackEnabled() const { return false; }`（非纯虚，默认返回 false） |
| `xbmc/cores/VideoPlayer/VideoRenderers/RenderManager.cpp` | mode=1 分支改为按"字幕轨已选中且可见"保持信号；`UnInit()` 中新增 `aml_dv_set_subtitles(false)` |

### 1.3 三个分支的边界

打补丁后的 `RenderManager.cpp` 实际逻辑：

```cpp
const bool dvSourceLevel5 =
    m_picture.hdrType == StreamHdrType::HDR_TYPE_DOLBYVISION &&
    CRenderSettingsCache::Get().m_dvStdL5.load(std::memory_order_acquire);
const int subsSignalMode =
    dvSourceLevel5
        ? CRenderSettingsCache::Get().m_dvL5SubsSignalMode.load(std::memory_order_acquire)
        : 0;

bool signalSubtitles = false;
if (subsSignalMode == 1)
{
  // When enabled: keep the L5 subtitle signal asserted for the whole time a subtitle
  // track is selected and visible, even between subtitle lines when no overlay is
  // attached to the current frame. The feature is documented to have no effect while
  // subtitles are restricted to the active picture area.
  signalSubtitles = m_playerPort->IsSubtitleTrackEnabled() &&
                    !(restrictAppliesToText || restrictAppliesToImage);
}
else if (subsSignalMode == 2 && hasOverlay)
{
  /* 原逻辑：按 L5 活动画面上下偏移与字幕实际位置判定 */
}
```

边界覆盖情况：

| 场景 | 处理 |
|---|---|
| mode=1，字幕轨选中且可见 | 保持信号（**本轮修复目标**） |
| mode=1，两行字幕之间的空帧 | 保持信号（**修复前会断**） |
| mode=1，字幕限活动画面区域 | 不保持（`restrictAppliesToText/Image` 纳入判断，符合文档说明） |
| mode=1，未选中任何字幕轨 | 不保持（`m_content.m_subtitleIndex < 0` 直接返回 false） |
| mode=1，非 DV L5 源 | `subsSignalMode` 恒为 0，不进 mode=1 分支 |
| mode=2 | 原逻辑保持不变（仅增加 `&& hasOverlay` 条件，与原 `if (hasOverlay)` 外层等价） |
| 退出播放 | `UnInit()` 中 `aml_dv_set_subtitles(false)`，不留残留信号 |

---

## 二、同区域其他问题排查

### 2.1 `aml_dv_set_subtitles` 调用点全覆盖

`RenderManager.cpp` 中该函数只有两个调用点，补丁均已覆盖：

| 行号（打补丁后） | 调用 | 覆盖情况 |
|---|---|---|
| 1842 | `aml_dv_set_subtitles(signalSubtitles)` | 渲染期，按新逻辑求值 |
| 1012 | `aml_dv_set_subtitles(false)` | `UnInit()`，**本轮新增** |

排查补丁目录，除 `RenderManager.cpp` 的上述两个调用点外，上游 `VideoPlayer.cpp` 的 `SetSubtitleVisible(false)` / `SetSubtitleVisibleInternal(false)` 里本来就有 `aml_dv_set_subtitles(false)` 清理调用；本次补丁未新增其它调用点。

### 2.2 `IsSubtitleTrackEnabled` 的继承链核实

`CVideoPlayer` 继承 `IRenderMsg`（`VideoPlayer.h` 第 259 行），
`IRenderMsg` 定义在 `RenderManager.h`，补丁在该接口新增非纯虚方法 `IsSubtitleTrackEnabled()`（默认返回 `false`）。
继承链成立，`override` 合法。

> 早期一次编译验证曾报 `marked 'override', but does not override`，
> 经追查是**编译检查工具的缺陷**（`compile_check.py` 的 include 改写把
> 构建产物目录一并改写，导致 `RenderManager.h` 解析到构建树的旧版本），
> 而非补丁问题。工具已修复，见 `docs/audit-R163-beta67-release-20261219.md`。

### 2.3 DVD 导航流单独处理（Blu-ray 走通用路径）

`IsSubtitleTrackEnabled()` 仅对 `DVDSTREAM_TYPE_DVD` 走 `GetSubtitleVisible()`：
DVD 导航器自己管理字幕流状态，用 `m_content.m_subtitleIndex` 判断会失准。
Blu-ray 字幕仍走通用路径（`m_content.m_subtitleIndex >= 0` + `GetSubtitleVisible()`），
与其它 demux 字幕一致。

---

## 三、本地验证

| 项 | 结果 |
|---|---|
| 补丁零 fuzz 应用 | 101/102/103 三补丁依次 `patch -p1 --fuzz=0` 成功，无 rej/orig |
| 真实交叉编译 | `compile_check_dvl5.sh` **2/2 通过**（VideoPlayer.cpp / RenderManager.cpp） |
| 双补丁回归 | `compile_check_all.sh` **16/16 通过**，契约未破坏 |
| 产物核验 | `kodi.bin` 含 `IsSubtitleTrackEnabled` 符号与 `L5 subs decision` 日志串 |
| 全量门禁 | `ci-local.sh` **FAIL=0 SKIP=0**（构建机原 10 步；本次补接 `compile_check_dvl5` 为第 11 步，待复跑） |
| 已进产物 | beta67（`1.0.1R1beta67`），已上架站点 |

---

## 四、未完成（需真机）

| 项 | 说明 |
|---|---|
| mode=1 字幕轨启用期间 sysfs 信号稳定性 | 需真机播放 DV Profile 8.1（L5）片源并观察字幕是否全程连续 |
| 关闭字幕 / 空场逻辑 | 需真机验证关闭字幕后信号正确落下 |
| 同区域观感回归 | 需真机确认 mode=2 行为与修复前一致、无副作用 |

真机验收项已写入 `firmware-site/DuneHD-真机回归矩阵.md` 第 15 条，
随 beta67 一起下发。

---

## 五、红线合规

- 未改动 dovi blob、dtb；
- `aml_dv_set_subtitles` 的调用语义未变，仅新增退出时的显式清理；
- 未触碰 skin.bluray / VS10 / FEL / AI PQ / 音频透传 / SSH / 8080 任何红线；
- 补丁作用域限定在 DV L5 字幕信号，不影响其它 HDR 类型（DV Profile 5 / HDR10 / HLG）。
