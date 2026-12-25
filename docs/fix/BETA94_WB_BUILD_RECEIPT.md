# beta94（1.0.1R1beta94）WB 构建、截屏花屏修复与发布回执

日期：2026-12-25
执行方：WB（本机沙箱 `/workspace/blu-ray-player-system-backup/CoreELEC-cpm`，builder 用户构建）
分支：`coreelec-21-cpm`（`dunehd-provision4k-firmware`）
对外版本：`1.0.1R1beta94`（`DUNE_RELEASE_TAG` 单点升至 beta94，beta93 已发布不复用）
镜像内组件口径：皮肤 `skin.bluray 2.0.0~rc171`、`script.dune-control 1.0.16`、`dune-features 1.0.11`、`dune-selftest v6.3`、TinyPPI `2.13.0`、`plugin.video.filteredmovies 1.6.7`（补丁 0001–0009），Kodi 内置补丁 25 个（24→25）。

## 一、系统化问题定位与开发工程师修复（R246）

用户反馈「截屏花屏，截取主界面正常」。按系统化问题定位技能先查源码、不动构建树，核出根因链路后移交开发工程师专家落地修复，详见 `docs/fix/R246_screenshot_corruption_fix.md`。

已确认根因（均可在构建树与内核源码核实）：
1. **为什么主界面正常、播放花屏**：主界面只读 GPU 界面层，R230 补丁 114 的整屏清屏重绘对主界面有效；播放时 `CScreenshotSurfaceAML::Capture()` 额外从 `/dev/amvideocap0` 抓一帧 Amlogic 硬件视频层像素混进字幕/OSD 层，主界面无视频层走失败回退故永远干净。
2. **视频层抓帧混入脏/错数据**：`ScreenshotAML.cpp` 未设输出格式（内核默认 `GE2D_FORMAT_S24_RGB`，`amvideocap.c:1125`，与代码 `[B,G,R]` 取值相反）；在无 `.llseek` 的驱动上用 `pread`；仅用 `readSize == buffSize` 判有效、不核对 `GET_FRAME` 实际宽高/格式，DV/10bit 等片源经 GE2D 转换出一帧错位纹理只要字节数凑满就被混入。
3. **播放时字幕/OSD 走异步 FBO 合成且残留状态**：默认 `m_videoAsyncFullscreenOSD=2`（`AdvancedSettings.cpp:154`）；`RenderGuiRenderTarget`（`RenderSystemGLES.cpp:526`）画 quad 不设投影矩阵（依赖残留矩阵）且末尾改非预乘 `GL_SRC_ALPHA` 不恢复，导致清屏重绘后字幕错位/局部重复。
4. **预乘 alpha 多乘一次**：原混合公式 `alpha*buffer + (1-alpha)*video` 对 GPU 预乘像素不成立。

修复（**R246**，新增补丁 `kodi-124-r246-screenshot-capture-fix.patch`，位于 123 之后、`kodi-dovi-cmv40-compat.patch` 之前；已发布补丁 114/120 原文件未改）：
- `ScreenshotSurfaceAML.cpp`（`Capture`）：在 `BeginRenderExclusion` 持 `m_guiRenderExclusion` 与 GfxContext 锁内，临时设 `m_videoAsyncFullscreenOSD=0`、`m_guiAlgorithmDirtyRegions=FILL_VIEWPORT_ALWAYS`、`m_guiBufferAgePartialRedraw=0`，让 OSD/字幕全部走主线程 `DoRender()` 直接画到 FBO 0 全屏 viewport；RAII `CScopeExit` 完整恢复全部设置与 GL 状态并 `EndRenderExclusion` + `MarkDirty()`。
- `ScreenshotAML.cpp`（`CaptureVideoFrame`）：显式 `AMVIDEOCAP_IOW_SET_WANTFRAME_FORMAT` 请求 `GE2D_FORMAT_S24_BGR`（`0x01500200`）；`pread` 改 `lseek + read`（处理 EINTR/短读）；`close` 前用 `GET_FRAME_FORMAT/WIDTH/HEIGHT` 核对格式、宽高与总字节数，任一不符即放弃视频混合、回退干净黑底 + 正确字幕；混合改预乘公式 `overlayRGB + (1-alpha)*videoRGB` 并 `std::clamp`。

## 二、固件增量构建（单轮，最终发布包）

命令（builder 用户，CCACHE_DISABLE=1）：
`PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` → `... scripts/image mkimage`

结果：release exit=0，mkimage exit=0，用时约 15m27s；25 补丁干净解包编译通过，变更包重编重打。证据日志在 `/workspace/cache/beta94-build-20261225/`（`release.log`、`mkimage.log`、`status.txt`、`compile_check.log`、`smoke.log`、`lint.log`、`kdk.log`、`skin_*.log`、`SHA256SUMS-target.txt`）。

## 三、构建后全量门禁与静态核对（最终树实测）

| 门禁/核对项 | 实测结果 |
|---|---|
| `bash tools/emby-r146/compile_check_all.sh` | exit 0，真实 PASS（非 SKIP）：25 补丁干净应用，`compile_commands.json` 真实交叉 flags 编译 **45/45 通过**，含 `ScreenshotSurfaceAML.cpp` / `ScreenshotAML.cpp` |
| `bash scripts/lint.sh -v` | exit 0，`FAIL=0 SKIP=0` |
| `bash scripts/smoke-test-dune` | exit 0，`PASS=473 FAIL=0 SKIP=29`（含 R246 正向断言块 PASS；29 项 SKIP 为 bluray 皮肤合理跳过与未传 `DUNE_FM_TARBALL`；README 状态同步前 1 条 R226「镜像版本追踪 README」判据因 README 尚写 beta93 而 FAIL，更新 README 至 beta94 后重跑转 PASS，最终日志 `smoke-final.log`） |
| `bash scripts/verify-kdk` | exit 0，`errors=0 warnings=0 muted=0` |
| 皮肤三项专项 | `skin_audit.py --root packages/mediacenter/kodi-theme-bluray`、`verify-skin-clean.py`、`skin_button_contract.py` 均 exit 0 |
| `/etc/os-release` 与 `/etc/release-notes` 首行 | `VERSION="1.0.1R1beta94"`；release-notes 首行 `DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta94（皮肤 2.0.0~rc171，dune-control 1.0.16，dune-features 1.0.11，dune-selftest v6.3）` |
| 组件版本与服务/入口 | skin `2.0.0~rc171`、dune-control `1.0.16`、TinyPPI `2.13.0`、FM `1.6.7`、selftest `v6.3`；`picture-preset-restore.service` 已启用；Home 7 槽 juku 与 typeId=1/2 路由齐全 |
| `kodi.bin` 与打包一致性 | 安装树 `/usr/lib/kodi/kodi.bin` SHA256 `6412f1c7b231a8647505ba7744678446bd9f47c0e42fde79ead77c2b52520ea9`；构建树源码含 `AMVIDEOCAP_IOW_SET_WANTFRAME_FORMAT`/`GET_FRAME` 校验与 `m_videoAsyncFullscreenOSD = 0`；最终 `.tar` 内 `SYSTEM` md5 自校验 OK，解出 squashfs 内 `kodi.bin` SHA256 与安装树逐字节一致 |

## 四、发布产物与站点上线核对

发布目录 `/workspace/firmware-site`（线上 `https://a306768c82f888957.app.workbuddy.host/?sharecode=VJLRPHHBVY`），beta93 旧包及其 `.sha256` 已从站点删除（线上 GET 含 Range 实测 404）。

| 产物 | 大小（字节） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta94.tar` | 273,408,000 | `cb1a6af83009cc6c1f017e8e2e9e1e8f782c5f58292e075744b7dc5abf13dc04` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta94-Generic.img.gz` | 249,710,849 | `4e0bed2da20795842de4ef87bb1293fa521535dcea0c46f98aca0c69939e5036` |
| `dune-selftest.txt`（自检 v6.3，beta94 未改自检脚本） | 184,834 | `8c4d4b0ed8ea9fa84ceafa148d1c45429c726f934757d0e0af29bca3408eca7d` |

同步更新与线上实测（HTTPS 实测通过）：
- `index.html`：标题/版本徽标/下载链接与 SHA256 改 beta94，新增 beta94 亮点区块、beta93 标历史版本，回归矩阵表补齐第 28 条（行号 1–28 连续）；线上 GET 200、内容与哈希一致。
- `log-paths.html`：版本、路径核对范围同步至 beta94/R246；线上 GET 200。
- `DuneHD-真机回归矩阵.md`（站点）：新增第 28 条（beta94 截屏验收），标题/判定统一 28 条。
- `/workspace/DuneHD-ProVision4K-更新日志.md`：新增 beta94 用户视角段落（不含编译/测试/补丁内部词），beta93 标历史版本，交付表当前包与 SHA256 更新。
- 线上实测：beta94 `.tar` / `.img.gz` 及各自 `.sha256` HEAD 均 200 且字节数精确一致；自检脚本线上 GET 200 且 SHA256 一致；旧 beta93 双包 GET（含 Range）返回 404。

## 五、剧库独立交付说明（不进镜像）

剧库插件 `plugin.video.juku 0.81.6 clean` 独立安装、不打包进固件，也不要安装仓库包。推荐包名 `plugin.video.juku-0.81.6-linux-arm64-clean.zip`，SHA256 `bb451293e08e81e61f6abe383c24da87daab3215ae66c3c91c65515483cc3b8a`（用户侧通过 Kodi「从 zip 安装」单独安装，安装前自行核对 SHA256）。

## 六、未闭环项（需用户真机执行，已在回归矩阵第 28 条列出）

源码编译与门禁通过不代表 GPU/驱动实机效果，以下必须刷入 beta94 后真机验证：
1. 主界面、播放中（有字幕无 OSD / 有字幕+OSD / 无字幕）、暂停（开/关 OSD）各截 1 张；
2. HDR / 双层杜比视界 FEL ISO（16193/15054/15085）、非 16:9（2.35:1 / 4:3）片源各截 1 张；
3. 连续快速截屏 5 张及截屏后 OSD 正常渲染；
4. 合格判据：干净视频背景（少数特殊片源取不到视频层时允许干净黑底）+ 位置正确、无错位重复的字幕/OSD，无左侧彩条/灰白噪点；自检 v6.3 真机 `FAIL=0`，回归第 27/26/25 条无退化。
