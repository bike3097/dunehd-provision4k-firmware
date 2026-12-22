# R214 真机播放日志 / 字体 / 监控误报修复报告

日期：2026-12-22  
范围：固件 R214（并入 beta75，脚本级）+ DuneRemote v1.3.9  
关联：`docs/fix/R212_log_v52_fix.md`、`docs/wb-followup-R214.md`

## 一、问题现象与真机取证

输入：beta74 新 `kodi.log`（19:06–19:48）、DuneRemote v1.3.8 日志与监控截图、Windows 电脑 SSH 真机检查（192.168.1.13）。

| 现象 | 取证结论 |
|---|---|
| 启动 `Loaded 0 TTF font file(s)`、18 条 LoadTTF 错误 | 字体文件存在且可读（`fzltdhk.ttf` 7,675,536 字节、`arial.ttf` 4,641,248 字节），盒子上用 FreeType 直接加载均成功；不是字体缺失/损坏。 |
| `ProbeResolutions failed`、GUI `1280x720@0.000Hz` | 当时 `hpd_state=0`、`disp_cap` 为空、`edid_parsing=ng`（电视/HDMI sink 未握手）。Kodi 无有效显示模式，字体缩放失败。 |
| R164 兜底未生效 | R164 只写 `/run/disp_add=1080p60hz`，Kodi 实际读取的是 `/storage/.kodi/userdata/disp_cap`；beta74 日志仍 0 TTF。真机临时写入 `userdata/disp_cap=1080p60hz` 并重启 Kodi 后，日志出现 `Loaded 12 TTF font file(s) for fontset 'Default' in 4 ms`，不再出现 `ProbeResolutions failed`。 |
| DuneRemote 显示 `AM-H265 · 软解` | JSON-RPC 实测 `Player.Process(videodecoder)=am-h265`、`Player.Process(videohwdecoder)=""`、`VideoPlayer.VideoCodec=hevc`，CPU 约 8%–25%。Kodi 的 `am-h265` 是 Amlogic 硬解；App 旧逻辑只认 `videohwdecoder=true/1`，把硬解误标成软解。 |
| DuneRemote 日志 WebSocket 刷屏 | Kodi 仅开 8080 WebHTTP，9090 未监听，App 每轮重连打 DEBUG/完整 ConnectException 堆栈；退避状态在前后台切换/重进页面后被重置。 |
| ISO `CAMLCodec::GetPicture` timeout、DV toggle stuck、vsync stall | 发生在 HPD=0/无 EDID、0 Hz GUI 环境下；渲染目标无法配置，画面/截图花屏与解码超时吻合。VFS 本身无 ISO 双层缓存（R211 skip CBlurayIsoCache 生效）。需电视/HDMI 正常握手后复测确认。 |
| MKV 两路 FastVFS 会话（115 直链 + 192.168.1.9:5211 代理） | R211 已绕过 Kodi CFileCache，但该次播放同时出现两路 FastVFS 会话，5211 代理 tail_fail/ reset 较多；属于播放源/代理配置侧重复，不是 Kodi 双层缓存。保留观察项，复测时确认是否仍出现。 |

## 二、固件修改（R214，并入 beta75）

1. `projects/Amlogic-ce/packages/mediacenter/kodi/scripts/aml-wait-for-dispcap.sh`
   - 保留 90s EDID 等待与 `/run/kodi-dispcap-pending` 标记。
   - 超时仍无真实 `disp_cap` 时，不再只写 `/run/disp_add`，而是写 `userdata/disp_cap=1080p60hz` 和标记 `userdata/.disp_cap_r214_fallback`，让 Kodi 以有效 1080p60 模式启动并正常加载 12 个 TTF 字体。
   - 已有用户自定义 `userdata/disp_cap` 时不覆盖。
   - 启动时若真实 `disp_cap` 已存在且标记匹配，自动删除兜底文件，避免限制电视真实 EDID 模式。
2. `projects/Amlogic-ce/packages/mediacenter/kodi/scripts/kodi.sh`
   - EDID 恢复监听同时识别 `kodi-dispcap-pending` 与 `.disp_cap_r214_fallback`；真实 `disp_cap` 出现后先清除匹配的兜底文件，再 `TERM kodi.bin` 由 systemd 重启读取真实 EDID。
3. `packages/addons/script/dune-features/scripts/dune-selftest.sh`
   - 20h 检查新增 R214 兜底通过条件，更新 0 TTF/ProbeResolutions 提示。
4. `scripts/smoke-test-dune`
   - 新增 R214 静态回归门禁（FALLBACK_MARK/FALLBACK_CAP/USERDISPCAP + kodi.sh 清理）。
5. `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta75`
   - 补充 R214 说明；皮肤 rc166、dune-control 1.0.14、FilteredMovies 1.6.7+0007、Kodi 补丁 101.50→109+dovi 不变，无需重编 kodi.bin。

### 本机验证

- `sh -n`：三个脚本通过。
- mock 功能测试：无 EDID 超时生成 `disp_cap=1080p60hz` + 标记 + pending；EDID 恢复后删除兜底与标记；用户自定义 `disp_cap=720p60hz` 不被覆盖。
- 真机 beta74 临时验证：新增 `userdata/disp_cap=1080p60hz` 并重启 Kodi → `Loaded 12 TTF font file(s) for fontset 'Default' in 4 ms`，无 `ProbeResolutions failed`（当时 HPD 仍为 0；真实电视 EDID 恢复后的自动清理需升级 beta75 复测）。
- 固件门禁：`smoke-test-dune` PASS=320 FAIL=0 SKIP=113（无镜像产物，新增 R214 检查 PASS）；`lint.sh -v` FAIL=0 SKIP=1（black/mypy/shellcheck/cppcheck/clang-tidy/ASan/kdk 全过）；`verify-kdk --strict` errors=0/warnings=0/muted=0。
- 未在本机交叉编译完整镜像；beta75 构建与真机复测由 WB/用户侧执行。

## 三、DuneRemote v1.3.9 修改

1. `KodiMediaParser.kt`：新增 `isHardwareDecoder(decoder, hwFlag)`：
   - `videohwdecoder=true/1/yes` → 硬解；
   - 解码器名 `am-*`/`aml-*`/`amlogic`/`mediacodec`/`omx`/`vaapi`/`vdpau`/`dxva`/`d3d11`/`nvdec`/`cuvid`/`rkmpp`/`mpp`/`cedar`/`videotoolbox`/`qsv` → 硬解；
   - `ff-*`/`ffmpeg`/`avcodec`/`sw-*`/`software` → 软解；
   - 解决 `am-h265` + 空 `videohwdecoder` 被显示为“软解”的问题，监控页现显示 `AM-H265 · 硬解`。
2. `KodiWebSocketClient.kt` / `RemoteViewModel.kt`：
   - 去掉每次重连的 DEBUG 与失败堆栈，仅首次失败记一条不带堆栈的 WARN；
   - 退避 2s→4s→…→60s，且跨前后台/重进页面保留退避截止时间，新连接成功后才重置；HTTP 轮询继续兜底。
3. 版本 `1.3.9 (versionCode 21)`；新增 3 个解码器判定单元测试。

### DuneRemote 验证结果

- `:app:testDebugUnitTest`：73/73 PASS，0 failures/errors/skipped。
- `:app:detekt`：0 issues（detekt.txt 为空）。
- `:app:lintDebug`：`No issues found.`
- `:app:assembleRelease`：BUILD SUCCESSFUL；v2 签名证书 `CN=Dune Remote`，SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`。
- APK：`apk/DuneRemote-v1.3.9.apk`（2,287,436 字节），SHA-256 `6628a3ca356ea9eb4a2c22df47c961c629b3e6441a5ec7cc139bf52f3fac82c7`。

## 四、仍需真机确认（不虚报）

1. 接好电视/功放，确认 `hpd_state=1`、`disp_cap` 非空后升级 beta75，检查 Kodi 日志 `Loaded 12 TTF`、无 `ProbeResolutions failed`，`userdata/disp_cap` 兜底自动删除。
2. 在真实 EDID 下复测 ISO/MKV 各 3 分钟：确认 `CAMLCodec::GetPicture timeout`、DV toggle、vsync stall、截图花屏是否随有效显示模式消失；如仍存在，抓取新 `kodi.log` 与 dmesg 继续定位解码/DV 链路。
3. 观察 MKV 是否仍同时存在 115 直链与 192.168.1.9:5211 两路 FastVFS 会话；若存在，检查 Emby 播放地址/本地代理配置，避免重复会话。
4. 安装 DuneRemote v1.3.9 后播放 H265/DV 影片，确认监控页显示 `AM-H265 · 硬解`，日志无 9090 重连堆栈刷屏。
