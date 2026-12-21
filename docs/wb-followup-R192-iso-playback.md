# WB 交接：ISO 播放无声 / OSD 导航异常 / 卡顿（R192）

日期：2026-12-21  
关联日志：用户上传 `dune-logs-v5.1-20261221_174716.tar.gz`，本机调试日志 `dune_debug.log`、`dune_debug2.log`、`dune_mainmovie.log`  
源码基线：`8f01635aff` + 本轮 R192 修改  
设备：`192.168.1.13`（CoreELEC，Kodi 21.3 rev `e0614d7a6713369bbcfe42152223f1cdaec3dbf1`，beta71）  
测试片源：Emby item `15037`，`emby://play/15037.iso`，`1917 (2019) 2160p TrueHD Atmos.bluray.iso`，91,409,088,512 字节

## 一、根因与结论

| 现象 | 根因 | 修复位置 | 本轮状态 |
|---|---|---|---|
| ISO 能起播但完全没有声音 | `disc.playback=1` 进入 BD-J 菜单；设备 TV EDID `aud_cap` 只报 PCM 2ch，`ApplyAudioCapability()` 由 HDMI 接收端能力生成 PSR15=`0x0001`，BD-J 认为播放器不支持 AC3/TrueHD/DTS-HD，选到无音轨 playlist（`Title 00152.mpls`，`audiostreams=[]`，`StreamNotAvailableException`） | Kodi fork 源码 `DVDInputStreamBluray.cpp`（WB 需重编）+ 默认 `disc.playback=2`（本仓库已改，设备已设置） | 设备临时修复：已设置 `disc.playback=2`；实测 6 条音轨，当前 `truehd_atmos` 8ch。源码补丁待 WB 合入重编 |
| 无法调用 OSD 导航 | BD-J 菜单/导航态下主电影未正常进入；另外每次 Kodi 启动会先弹出 CoreELEC release-notes 的 `DialogTextViewer`（窗口 10147），会占用焦点，需先 Back 关闭；清理后 `disc.playback=2` 下 OSD 可正常打开并上下左右移动焦点 | Kodi fork 源码 PSR15 修复 + 默认 `disc.playback=2`；WB 重编后用物理遥控复测两种碟片模式 | 已在设备上复测通过（JSON-RPC `Input.ExecuteAction osd` → 窗口 12901，`Input.Right/Down/Left/Up` 焦点切换正常） |
| 播放卡顿/停住 | `ActiveAreaDetector` 对 ISO 走 `udf://` 打开 `BDMV/STREAM` 并选最大 `.m2ts`，在 5/18/32/46/60/74/88% 位置连续 seek 解码；每次启动新的 FastVFS 会话，91GB ISO 产生数十次 `worker reset`，与主播放争用连接/带宽，实测正片在 11.1s 停住而扫描线程仍在刷 reset | Kodi fork 源码 `ActiveAreaDetector.cpp`、`RenderManager.cpp`（WB 需重编）；FastVFS 403 重试已在本仓库补丁修复 | **设备侧设置无法禁用扫描线程**，需 WB 合入补丁并 clean build 后复测 |
| 播放中偶发读到过期 CDN 签名 403 后永久挂起 | FastVFS 把 LitePan 302 后的 115 短时效签名 URL 缓存在 `m_effective_url`；过期返回 403 时旧代码直接 `permanent error, no retry (wait for seek)`，不会回原始 URL 重新 302 | 本仓库已修改：`tools/fastvfs-harness/src/CurlBuffer.cpp`、`kodi-101.50-builtin-fastvfs.patch`，并新增回归测试 | 已完成并本地验证：engine harness `PASS=42 FAIL=0`，builtin harness `PASS=55 FAIL=0`；随 beta72 重编生效 |

## 二、WB 需要合入的 Kodi 源码补丁

补丁文件：`docs/fix/patches/R192-iso-playback.patch`（基于本机 `/home/user/audit-kodi/kodi-dune` 快照生成，已 `patch -p1 --dry-run` 通过）。

在 WB 的 Kodi 构建源码根目录执行：

```bash
patch -p1 --dry-run < docs/fix/patches/R192-iso-playback.patch
patch -p1 < docs/fix/patches/R192-iso-playback.patch
```

如果 WB 构建树与快照行号/上下文有差异，按下面三处手动合入：

### 1. `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamBluray.cpp`

将 `CDVDInputStreamBluray::ApplyAudioCapability()` 整体替换为：

```cpp
void CDVDInputStreamBluray::ApplyAudioCapability() const
{
  // PSR15 声明的是播放器自身可解码的蓝光音频能力，不是 HDMI 接收端的透传能力。
  // 电视只报 PCM 2ch 时 aml_get_hdmi_audio_caps() 只给出 0x0001，旧实现直接把
  // PSR15 设成 0x0001，BD-J 会认为播放器不支持 AC3/TrueHD/DTS-HD，从而选不到
  // 主音轨（StreamNotAvailableException）或落到无音轨 playlist。
  // Kodi/FFmpeg 在没有透传或透传不兼容时会自行解码为 PCM，因此 PSR15 固定声明
  // Kodi 支持的完整蓝光音频解码集合，不能由接收端 EDID 决定。
  const AMLHdmiAudioCaps sinkCaps = aml_get_hdmi_audio_caps();
  const uint32_t acap =
      BLURAY_ACAP_LPCM_48_96_STEREO_ONLY |
      BLURAY_ACAP_LPCM_48_96_SURROUND |
      BLURAY_ACAP_LPCM_192_STEREO_ONLY |
      BLURAY_ACAP_LPCM_192_SURROUND |
      BLURAY_ACAP_MLP_STEREO_ONLY |
      BLURAY_ACAP_MLP_SURROUND |
      BLURAY_ACAP_DDPLUS_STEREO_ONLY |
      BLURAY_ACAP_DDPLUS_SURROUND |
      BLURAY_ACAP_DDPLUS_DEP_STEREO_ONLY |
      BLURAY_ACAP_DDPLUS_DEP_SURROUND |
      BLURAY_ACAP_DD_STEREO_ONLY |
      BLURAY_ACAP_DD_SURROUND |
      BLURAY_ACAP_DTSHD_CORE_STEREO_ONLY |
      BLURAY_ACAP_DTSHD_CORE_SURROUND |
      BLURAY_ACAP_DTSHD_EXT_STEREO_ONLY |
      BLURAY_ACAP_DTSHD_EXT_SURROUND;
  logM(LOGINFO,
       "CDVDInputStreamBluray: audio capability PSR15 0x{:04x} (full decoder set; HDMI sink aud_cap valid={})",
       acap, sinkCaps.valid);
  bd_set_player_setting(m_bd, BLURAY_PLAYER_SETTING_AUDIO_CAP, acap);
}
```

注意：这些 `BLURAY_ACAP_*` 符号原函数已全部使用，不需要新增头文件；不要改成数字硬编码。

### 2. `xbmc/cores/VideoPlayer/VideoRenderers/ActiveAreaDetector.cpp`

(a) `ScanFileForActiveArea()` 开头在检查 `plugin://`/`pvr://` 之后、解析 `bluray://` 之前加入：

```cpp
  // ISO/IMG（含 udf:// 包装的 Emby ISO）禁止走 UDF 全盘扫描：扫描线程会新建一条
  // FastVFS 会话，按 5%~88% 多个采样点对整盘发远距 Range 请求，91GB ISO 会触发
  // 数十次 worker reset 并抢占播放带宽，导致正片读超时/卡死。黑边检测交给 L5
  // 与手动比例机制，这里直接跳过（不打开 udf://，不占额外并发会话）。
  if (URIUtils::HasExtension(filePath, ".iso|.img") ||
      filePath.compare(0, 6, "udf://") == 0)
  {
    logM(LOGINFO, "skipping ISO/UDF active-area scan: {}", filePath);
    out.reason = "unsupported-iso";
    return out;
  }
```

并删除原 `else if (URIUtils::HasExtension(filePath, ".iso|.img")) { ... udf:// ... }` 分支（已被上面的提前返回覆盖，避免死代码）。

(b) `RunOneScan()` 的 `if (!result.valid)` 分支开头加入：

```cpp
    if (std::strcmp(result.reason, "unsupported-iso") == 0)
    {
      // ISO 永久跳过：直接进入最长退避，避免每秒重试刷日志
      m_consecFailedScans = 20;
      m_periodicEnabled.store(false, std::memory_order_release);
      return false;
    }
```

（`<cstring>` 已在该文件 include。）

### 3. `xbmc/cores/VideoPlayer/VideoRenderers/RenderManager.cpp`

加入头文件：

```cpp
#include "utils/URIUtils.h"
```

将 `Configure()` 中：

```cpp
      const bool discSource = StringUtils::StartsWith(filePath, "bluray://");
```

改为：

```cpp
      const bool discSource = StringUtils::StartsWith(filePath, "bluray://") ||
                              URIUtils::HasExtension(filePath, ".iso|.img");
```

这样 Emby ISO 在 `Configure` 阶段也与 `bluray://` 一样先挂起扫描，避免菜单/起播阶段立即开第二条 FastVFS 会话。

## 三、FastVFS 403 补丁（已在本仓库完成）

- 修改文件：
  - `tools/fastvfs-harness/src/CurlBuffer.cpp`
  - `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch`
- 行为：
  - Worker 收到 401/403/404/408/410/429/5xx 时，清空缓存的 `m_effective_url`，回到原始 URL 重新获取 302 新签名；
  - 最多重试 `m_net_max_retries`（5）次，每次 250ms 可被 seek/reset/stop 打断的退避；
  - 重试成功继续播放；耗尽后保持原有 `m_has_error=true` + 等待 seek 行为，并输出 `retry limit reached` 警告；
  - 不再出现 `Worker HTTP 403 permanent error, no retry (wait for seek).` 后永久卡死。
- 测试：`test_server.py` 新增 `/expired-redirect.iso`、`/signed/1.iso`、`/always-403.iso`；两个 harness 各新增过期签名刷新重试与持续 403 有界失败用例。

WB 构建时确认 kodi 包应用的是本仓库更新后的 `kodi-101.50-builtin-fastvfs.patch`（FastVFS 源码会生成到 `xbmc/filesystem/StreamFast/CurlBuffer.cpp`），无需额外手工修改。

## 四、本轮已在本仓库落地的其他修改

1. `projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml`
   - 新增 `<setting id="disc.playback">2</setting>`，新刷机/重置默认直接播放主电影，绕开 BD-J 选不到音轨与菜单态干扰 OSD；用户仍可在设置里切回菜单模式。
2. 设备 `192.168.1.13` 已通过 JSON-RPC `Settings.SetSettingValue` 将 `disc.playback` 设为 `2` 并写入 `/storage/.kodi/userdata/guisettings.xml`（临时 `advancedsettings.xml` 已删除；调试播放已停止）。

## 五、WB 重编后验收清单（beta72）

1. **构建**：clean build Kodi + 镜像；确认日志包含新 PSR15 与 ISO skip 代码。
2. **播放 1917 ISO（disc.playback=2 与 =1 各测一次）**：
   - 起播后 `Player.GetProperties`：`audiostreams` 非空（该片 6 条，当前应含 `truehd_atmos` 8ch），`time` 连续增长至少 60 秒；
   - `kodi.log`：
     - 出现 `audio capability PSR15 0x.... (full decoder set; ...)`，不再是 `0x0001 from HDMI sink`；
     - 出现 `skipping ISO/UDF active-area scan: emby://play/15037.iso`；
     - 播放期间不再出现第二路 `FastVFS: opened`（ActiveArea 扫描会话）和批量 `worker reset`；
     - 若遇到签名过期，应看到 `refreshing original URL and retrying` 后继续播放，不能出现 `permanent error, no retry` 卡死。
   - 画面不卡顿，声音正常（HDMI PCM 2ch 输出仍有声；透传开启时功放能收到 TrueHD）。
3. **OSD 导航**：
   - 先确认启动 release-notes 文本弹窗已关闭（见第六节观察项）；
   - 实际遥控器按 OSD/Menu 键呼出 OSD，上下左右移动焦点、选择「暂停/播放/快进/字幕/音轨/停止」均有效；
   - JSON-RPC 辅助：`Input.ExecuteAction osd` 后 `GUI.GetProperties` 应返回 `currentwindow id=12901`（全屏 OSD），焦点移动后 `currentcontrol` 改变。
4. **FastVFS 回归**：
   - 运行 host/builtin harness（静态 libcurl >= 8.6 或系统 libcurl >= 7.83）：engine `PASS=42 FAIL=0`，builtin `PASS=55 FAIL=0`；
   - 运行 `bash scripts/verify-kdk` 与 `bash scripts/lint.sh` 确认 0 警告 0 错误。
5. **带宽实测**：设备 `eth0` 无载波，只有 `wlan0` up；2026-12-21 在设备上用 `curl -r 0-52428799` 经 LitePan 实测下载 50MiB 用时 2.97s，速率 **17.65MB/s（约 141Mbps）**，高于该 91GB ISO 平均码率约 12.8MB/s（~102Mbps），因此 WiFi 吞吐不是本次卡顿主因（主因是 ActiveArea 扫描会话与 403 挂起）。若后续在更差信号环境验收，再接有线千兆或确认 5GHz 速率。

## 六、附带观察（不阻断，请 WB 评估）

- 每次 `systemctl restart kodi` 后约 4 秒，`service.coreelec.settings/oe.pyc` 的 `RNOTES/BOOT_HINT=UPDATE` 路径会打开 `DialogTextViewer`（标题「文本查看器」），挡住主页/OSD 焦点，按两次 Back 才回到主界面。测试日志见 `dune_debug2.log` 18:12:41、`dune_mainmovie.log` 18:14:21。它不是 `script.bluray.diag`，与本次 ISO 修复无关，但会干扰“重启后直接呼出 OSD”的验收；建议 WB 检查 release-notes 的 boot hint 是否被正确清除，或在 beta72 确认真机是否仍复现。
- 设备 `audiooutput.passthrough` 当前为关闭、输出为 HDMI PCM 2ch；PSR15 修复按“播放器可解码能力”声明，不改变实际音频输出链路。

## 七、回报

- 合入 `R192-iso-playback.patch` 与 FastVFS 补丁后构建 beta72，回传构建日志/镜像 SHA 与真机验收结果（音轨列表、60 秒时间推进、无扫描 reset、OSD 焦点、403 重试日志）。
- 如 WB 构建树与补丁上下文不一致，按第二节代码片段手工合入并说明文件行号差异。
