# 启动日志次要问题定位与处理报告（R3）

## 现象与范围

用户要求处理 boot-trace 中除"进桌面"根因之外的次要问题。本轮基于第二轮实机日志（11 个文件，1727 行）逐文件读取，提取全部 error/warning/fatal 行，按"可修/不可修、有害/无害"分类处理。

## 日志次要问题全景

按去重后的错误行统计（同一条内核日志因被多个 crash 日志重复收录，显示为 8 次，实际各发生 1 次）：

| 问题 | 日志原文 | 真实发生 | 性质 | 处理 |
|------|----------|----------|------|------|
| ALSA 设备名格式迁移 | `audio output device setting has been updated from 'ALSA:surround71:CARD=AMLAUGESOUND,DEV=0' to '...DEV=0\|AML-AUGESOUND'` | 首次启动 | Kodi 21 设备名格式升级竞态 | **已修复** |
| PCM 写失败 | `snd_pcm_writei returned -77 (File descriptor in bad state)` + `CActiveAESink::OutputSamples - failed` | 首次启动 20 次 | 设备名迁移瞬间旧 fd 失效 | **已修复**（同上根因） |
| UPower 缺失 | `org.freedesktop.UPower was not provided` / `battery information will not be available` | 每次 Kodi 重启各 1 次 | 机顶盒无电池 | 不改（无害） |
| PTP 初始化 | `meson6-dwmac ... fail to init PTP` | 1 次 | 4.9 内核 dwmac PTP | 不改（内核层） |
| proc 挂载选项 | `proc: unrecognized mount option "hidepid=invisible"` | 1 次 | systemd 255 与 4.9 procfs 语法差异 | 不改（内核层） |
| OP-TEE keybox | `tee_rpmb_verify_key_sync_counter: Verify key returning 0xffff0008` | 1 次 | RPMB key 未烧录，紧接 `TEE_Video_Load_FW success` | 不改（硬件安全层） |
| HDMI DDC | `hdmitx: E: ddc w1b 0x54 0x20 0x00` | 1 次 | EDID 探测，紧接 `setting mode 1080p60hz` 成功 | 不改（硬件层） |
| 水印检查 | `checking watermark status return 0xFFFFFFFF` | 1 次 | 内核 watermarks 检查正常返回 | 不改（内核层） |

## 已确认事实 / 尚未确认假设

- **已确认**：音频错误的根因是 Kodi 21 的 `CActiveAE::ValidateOutputDevices()` 把旧格式 ALSA 设备名迁移为新格式（带 `|AML-AUGESOUND` 卡描述后缀），迁移瞬间已打开的 PCM fd 失效，导致 `-77 (EBADFD)`。证据：日志中 from→to 原文，以及 Kodi 源码 `ActiveAE.cpp:3199`。
- **已确认**：该迁移是一次性的——20 次 -77 只集中在 crash-1-1（首次启动），crash-1-2~4 不再出现，说明 Kodi 已把新名保存到 `/storage/.kodi/userdata/guisettings.xml`。
- **尚未确认**：预置新格式能在所有 4Pro 实机上完全消除警告（不同机器声卡描述串可能略有差异）。Kodi 的 ValidateOutputDevices 会自动纠正，故最坏情况只是回落到现在的行为，不会新增故障。

## 已实施修复

**设备级 guisettings.xml 预置 ALSA 新格式设备名**（`projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml`）：

```xml
<audiooutput>
  <setting id="audiooutput.audiodevice" value="ALSA:surround71:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND" />
  <setting id="audiooutput.passthroughdevice" value="ALSA:iec958:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND" />
</audiooutput>
```

取值来自实机日志中 Kodi 自动迁移后的目标格式。首次启动即为规范名，`ValidateOutputDevices` 不再触发迁移，-77 竞态消除。对已有 `/storage` 配置的老用户无影响（用户配置优先）。

## 未修改项及理由

按系统化流程的"最小修复"原则，以下项**不作为修复**：

- **UPower**：机顶盒无电池，Kodi 查询失败后自动 fallback 到"无电池信息"，功能无影响。安装 upower 服务会引入无用的 DBus 守护进程，收益为负。
- **PTP / hidepid / watermark**：4.9 内核层行为，网络、`/proc` 挂载、系统均正常。修改需动内核或 systemd 二进制，风险远超收益。
- **OP-TEE keybox / HDMI DDC**：安全芯片与 HDMI 硬件的正常初始化日志，紧随其后的均为成功（视频固件加载成功、1080p60 设置成功）。

这些属于"日志噪音"而非故障，强行消除需要改内核甚至硬件初始化，不符合"一次只改一个变量、最小修复"的定位纪律。

## 验证结果

- `make release` 330/330 零错误；`make image` 零错误。
- 最终镜像核验：
  - 音频预置：`guisettings.xml` 含两条 `|AML-AUGESOUND` 新格式值 ✅
  - R2 皮肤修复仍在：manifest 含 `skin.dunehd`（estuary=0）、kodi-config sqlite 兜底、settings.xml default=skin.dunehd ✅
  - 8080 端口：`webserver=true`、`port=8080` 保留 ✅

## 未覆盖范围

沙箱无 4Pro 硬件，**未做真机启动验证**。本轮为静态证据 + 源码级定位。请刷入新包后确认进桌面情况；进桌面是 R2 三项修复的目标，本轮音频修复不影响该路径。

## 交付

- 新包：`DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261207192046-Generic.img.gz`（263M，SHA256 `70802357cc4ae547aef9b98d8303030a9068281cc472c53059cb2b2c879d718a`）
- 本包 = R2（进桌面三项修复）+ 本轮音频设备名次要修复
