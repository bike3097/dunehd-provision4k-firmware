# R246 固件截屏花屏修复（Kodi 补丁 124 / beta94）

## 1. 现象与影响

- 用户反馈：固件截屏花屏，截取主界面正常；播放视频（含 HDR/字幕场景）或暂停时截屏出现花屏，表现为左侧彩条、灰白噪点、字幕横纵错位重排/局部重复或满屏噪点。
- 已发布版本 `1.0.1R1beta93` 携带补丁 114（`kodi-114-r230-screenshot-aml-backbuffer.patch`）与补丁 120（`kodi-120-r233-screenshot-delete-array.patch`）。两者原文件**禁止改动**，本轮新增补丁 124（`kodi-124-r246-screenshot-capture-fix.patch`）叠加以最小可控方式修复，并将 `DUNE_RELEASE_TAG` 升至 `1.0.1R1beta94`（本阶段不执行固件构建/发布）。

## 2. 已确认事实与源码行号证据

> 证据目录（只读核对，未写入）：
> - `$K = build.DuneHD-Amlogic-ng.arm-21/build/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1`
> - `$L = build.DuneHD-Amlogic-ng.arm-21/build/linux-fb3ddc33631576a725322e2fd53aff03f4f626b8`

### 2.1 已证实（源码静态证据）

1. **主界面正常、播放/暂停花屏的路径差异**：
   - `$K/xbmc/platform/linux/ScreenshotSurfaceAML.cpp:138`：`Capture()` 末尾调用 `CScreenshotAML::CaptureVideoFrame(m_buffer, m_width, m_height)`（默认 `bBlendToBuffer=true`，见 `$K/xbmc/utils/ScreenshotAML.h`）。
   - 视频在 Amlogic 独立硬件视频层显示，GUI backbuffer 在播放时主要是透明 OSD/字幕 overlay；主界面无视频帧可捕获时 `amvideocap` 读取失败，直接保留纯 GUI backbuffer，故主界面干净。一旦视频层捕获“成功返回”但格式/内容/对齐不符，错误像素直接混进 overlay，必花。
2. **`ScreenshotAML.cpp` 视频层捕获四处缺陷**（`$K/xbmc/utils/ScreenshotAML.cpp:30,56-61,74,105-107`）：
   - 未设置 `AMVIDEOCAP_IOW_SET_WANTFRAME_FORMAT`，内核默认 `want.fmt = GE2D_FORMAT_S24_RGB`（`$L/drivers/amlogic/media/video_sink/amvideocap.c:1125`）。内存字节序与 `GE2D_COLOR_MAP_RGB888` 对应，而混合代码把 `videoPtr[0]` 当 B、`videoPtr[2]` 当 R（`ScreenshotAML.cpp:105-107`），颜色通道颠倒且未显式锁定格式。
   - 驱动 `amvideocap_fops`（`amvideocap.c:1006-1018`）无 `.llseek`，却使用 `pread(captureFd, ..., 0)`。内核 `amvideocap_read`（`amvideocap.c:925-995`）以 `*ppos == 0` 触发新捕获、非 0 偏移只从旧捕获拷贝剩余字节并推进 `*ppos`；`pread` 通过 `file_ppos` 传临时偏移，语义和权限均不可靠。
   - 仅以 `readSize == buffSize` 判断成功，未用 `AMVIDEOCAP_IOR_GET_FRAME_FORMAT/WIDTH/HEIGHT` 校验驱动实际输出参数（`amvideocap.c:782-808` 通过 `copy_to_user` 返回 `priv->out` 字段，`out` 在捕获成功后才写入，`amvideocap.c:697-707`）。`out.width_aligned` 在驱动里被赋值为 `out.width`（即请求的 `want.width`，`amvideocap.c:686,703`），`byte_per_pix` 对 `GE2D_FORMAT_S24_BGR`/`S24_RGB` 为 3（`amvideocap.c:193-209`）。
   - 混合公式 `alpha * buffer[c] + (1 - alpha) * videoPtr[c]` 对非预乘 overlay 颜色再做一次 `alpha` 加权。Kodi GLES 字体贴图/纹理使用 `glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE_MINUS_DST_ALPHA, GL_ONE)`（`$K/xbmc/guilib/GUITextureGLES.cpp:93`、`GUIFontTTFGLES.cpp:129`），在全屏透明清屏（`0,0,0,0`）上叠加后颜色已被源 alpha 预乘；FBO 合成路径亦使用 `glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)`（`$K/xbmc/rendering/gles/RenderSystemGLES.cpp:578`），证明 GUI 纹理/FBO 按预乘 alpha 语义合成。
3. **`ScreenshotSurfaceAML.cpp` GL overlay 捕获缺陷**：
   - 默认 `m_videoAsyncFullscreenOSD = 2`（`$K/xbmc/settings/AdvancedSettings.cpp:154`），`m_guiAlgorithmDirtyRegions = DIRTYREGION_SOLVER_FILL_VIEWPORT_ON_CHANGE`（`AdvancedSettings.cpp:452`），`m_guiBufferAgePartialRedraw = 1`（`AdvancedSettings.cpp:455`）。
   - `CGUIWindowManager::Render()`（`GUIWindowManager.cpp:3124+`）在 mode 2 调 `SelectFullscreenOverlayCompositeSource()`，`RenderPassSingle/Dual`（`2948-3005`、`3014-3092`）在 `GetFullscreenOverlayCompositeTarget()`（`2680-2704`）非空时对 `IsAsyncFullscreenOverlayDialog`（含 OSD 等异步 dialog）跳过 `DoRender()`，改走 `CompositeFullscreenOverlay` → `CRenderSystemGLES::RenderGuiRenderTarget`（`RenderSystemGLES.cpp:526-636`）。
   - `RenderGuiRenderTarget` 用像素坐标 `rect.x1..x2` 填顶点 `ver` 后直接 `glDrawElements`（`602-615`），**函数内未设置正交投影矩阵 uniform**（`GUIShaderGetMatrix` 在 `1536`），依赖此前残留的矩阵；按 `content` rect 只画局部 quad（`539-559`），末尾还强行 `glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)`（`634`）且不恢复。补丁 114 先 `glClear` 清成透明黑再 `Render()`，一旦进入该合成路径，OSD/字幕即按错误矩阵/局部 content 画入，未覆盖区域只剩清屏黑，造成错位、重复或黑块。
   - `Render()` 在 `guiAlgorithmDirtyRegions == DIRTYREGION_SOLVER_FILL_VIEWPORT_ON_CHANGE` 时按 `dirtyRegions` 逐区域 `SetScissors(i)` 后 `RenderPass()`（`3302-3321`），与清屏后必须全屏覆盖的要求冲突。
   - 原 `finishCapture()` 在 `glReadPixels` 后、`CaptureVideoFrame` 前手动调用，提前 return 路径（如 viewport 非法）与正常路径分散，缺少 scissor box、blend func/enable、depth、pack alignment、FBO 绑定、render order 等完整保存恢复。

### 2.2 待真机验证（当前无法在本机证实的硬件行为）

- 内核 GE2D 转换在 10bit、隔行（interlace/DI，`amvideocap.c:359-398` 的 `height_after_di` 分支）、Dolby Vision 双层 EL/BL 合并或特定非 16:9 片源下，实际输出的帧内容是否正确，源码层无法替代真机视频平面验证；本补丁通过严格 `GET_FRAME_*` 三项校验 + 读取长度校验把关，不通过则回退干净黑底，**但特定片源下即使校验通过画面内容是否完全对应播放平面仍需真机抽测**。
- `O_RDWR` 阻塞 `read` 在无视频/暂停特定状态下驱动内部等待时长由 `wait_max_ms`（默认 0，非 `AT_END` 时阻塞 `waitdelay = HZ*10`，见 `amvideocap.c:931-938`）决定，本机无真机无法测得实际耗时上限。

## 3. 最小修复内容（补丁 124）

仅修改两个 `.cpp`（均已包含在补丁 124 的 `+++ b/` 中，并被 `compile_check_all.sh` → `compile_check.py` 自动按补丁推导编译）：

### 3.1 `xbmc/platform/linux/ScreenshotSurfaceAML.cpp`（`CScreenshotSurfaceAML::Capture()`）

- 保持 `BeginRenderExclusion()` + `GfxContext` 锁（持锁期间 worker 线程被 `m_guiRenderExclusion` 阻塞在 `GUIWindowManager.cpp:1666`，不会并发渲染）。
- 使用匿名命名空间 RAII `CScopeExit`：
  - 第一级 guard 无条件 `gui->GetWindowManager().EndRenderExclusion()`；
  - 第二级 guard（在内层作用域先析构，先于 `EndRenderExclusion`）完整恢复临时改过的三项 `AdvancedSettings`（`m_videoAsyncFullscreenOSD`、`m_guiAlgorithmDirtyRegions`、`m_guiBufferAgePartialRedraw`）并 `MarkDirty()`，恢复保存的全部 GL/GraphicContext 状态：`GL_FRAMEBUFFER_BINDING`、`GL_VIEWPORT`、blend func（`glBlendFuncSeparate`）与 `GL_BLEND` 开关、`GL_DEPTH_TEST`/`GL_DEPTH_WRITEMASK`、`GL_COLOR_WRITEMASK`、`GL_COLOR_CLEAR_VALUE`、`GL_PACK_ALIGNMENT`、`gfx.SetRenderOrder`、`gfx.SetScissors(savedGfxScissors)`、原始 `glScissor` 与 `GL_SCISSOR_TEST` 开关。所有提前 `return false` 均自动走统一清理。
- 捕获期间临时设置 `m_videoAsyncFullscreenOSD = 0`（`GetFullscreenOverlayCompositeTarget()` 在 mode 0 直接返回 `nullptr`，`RenderPassSingle/Dual` 对所有运行中窗口/字幕/OSD dialog 调实时 `DoRender()`，不碰 worker FBO 合成，也不改 `m_fullscreenOverlayCompositeSource` 成员，结束恢复设置后正常帧自动回到原 mode 2）、`m_guiAlgorithmDirtyRegions = DIRTYREGION_SOLVER_FILL_VIEWPORT_ALWAYS`（`0`，走无局部 scissor 的单次 `RenderPass()`）、`m_guiBufferAgePartialRedraw = 0`。
- 显式 `glBindFramebuffer(GL_FRAMEBUFFER, 0)`、`glViewport(0, 0, gfx.GetWidth(), gfx.GetHeight())`、关闭 scissor 并 `gfx.ResetScissors()` 后清屏透明黑、`MarkDirty()` + `Render()` + `glFinish()`。读回前再次绑定 FBO 0、设全屏 viewport、`glPixelStorei(GL_PACK_ALIGNMENT, 4)`，读 `GL_VIEWPORT` 核对 `[0, 0, screenW, screenH]` 与 `m_width/m_height` 完全一致；`m_stride = m_width * 4`。
- 读回 `GL_RGBA`/`GL_UNSIGNED_BYTE` 后做 Y 翻转并显式重排 `[R,G,B,A] → [B,G,R,A]`，与 `CPicture::CreateThumbnailFromSurface(..., XB_FMT_A8R8G8B8, ...)`（`$K/xbmc/pictures/Picture.cpp:66`）期望的内存顺序一致。`m_buffer` 由 `std::unique_ptr` 成功后 `release()`，无泄漏/重复释放（补丁 120 的 `delete[]` 不动）。
- 内层 GL/排除域结束后（GL 状态与 `EndRenderExclusion` 已恢复）再调用 `CScreenshotAML::CaptureVideoFrame(m_buffer, m_width, m_height, true)`。

### 3.2 `xbmc/utils/ScreenshotAML.cpp`（`CScreenshotAML::CaptureVideoFrame()`）

- 本地定义 ioctl 宏（沿用原文件本地定义方式，因为 `<linux/amlogic/...>` 头不在交叉工具链 uapi include 路径中）：
  - `AMVIDEOCAP_IOW_SET_WANTFRAME_FORMAT`：`_IOW('V', 0x01, int)`（内核 `amvideocap.h`）；
  - `AMVIDEOCAP_IOR_GET_FRAME_FORMAT / WIDTH / HEIGHT`：`_IOR('V', 0x10 / 0x11 / 0x12, int)`（内核用 `copy_to_user` 写回 int，传指针并在 `close` **之前**查询）；
  - `AMVIDEOCAP_IOW_SET_WANTFRAME_AT_FLAGS`：`_IOW('V', 0x06, int)`，设 `CAP_FLAG_AT_CURRENT = 0`；
  - `GE2D_FORMAT_S24_BGR = 0x01500200`：注释标明来源 `include/linux/amlogic/media/ge2d/ge2d.h`（`GE2D_FMT_S24_RGB = GE2D_LITTLE_ENDIAN(1<<24)|0x00200`，`GE2D_COLOR_MAP_BGR888 = 5<<20`，或值 `0x01500200` = 22020608，驱动 `amvideocap_format_to_byte4pix(GE2D_FORMAT_S24_BGR)` 返回 3）。保证交叉编译 100% 可过，无需依赖内核源码树路径。
- 驱动 `amvideocap_ioctl` 对 `SET_WANTFRAME_*` 按**值**读取 `arg`（`amvideocap.c:762-777`），所以 `SET_WANTFRAME_FORMAT` 传 `GE2D_FORMAT_S24_BGR` 整数值而非地址；格式、宽、高 ioctl 任一 `< 0` 立即关闭 fd 回退（不动 overlay）。
- 行宽：`alignedWidth = (iWidth + 31) & ~31`，`stride = alignedWidth * 3`，`buffSize = stride * iHeight`，并限制 `alignedWidth <= 3840`、`iHeight <= 2160`（对应驱动 `CAP_WIDTH_MAX/HEIGHT_MAX`）。1920/3840 本身已是 32 倍数，`alignedWidth == iWidth`。
- 弃用 `pread`：先 `(void)lseek(captureFd, 0, SEEK_SET)`（驱动无 `.llseek` 时返回 ESPIPE，仅记 debug 日志并忽略，新 open 的 fd `f_pos` 本就为 0），再循环 `read(captureFd, videoBuffer + totalRead, buffSize - totalRead)` 处理 `EINTR`，遇非 EINTR 错误或返回 0（短读结束）退出。
- `close(captureFd)` 之前读取 `outFormat/outWidth/outHeight`；要求三项 ioctl 均成功、`totalRead == buffSize` 且无读错误、`outFormat == GE2D_FORMAT_S24_BGR`、`outWidth == alignedWidth`、`outHeight == iHeight`。**任一不符立即 `return`，一个字节都不写入 `buffer`** —— 保留干净 overlay，后续 `CScreenShot::TakeScreenshot`（`$K/xbmc/utils/Screenshot.cpp:55-60`）把 alpha 置 0xFF 后背景即为干净黑，字幕/OSD 完整正确（符合 `docs/wb-followup-R230.md:38` 验收口径）。
- 混合采用预乘 alpha 的 Porter-Duff OVER：`alpha == 0` 直接写纯视频 BGR；`alpha == 255` 保留 overlay RGB；`0 < alpha < 255` 用 `overlay[c] + (255-alpha)/255.0f * video[c]`（加 0.5 四舍五入并 `std::clamp(..., 0, 255)` 防溢出回绕），末尾 `buffer[3] = 0xff`。BGR 顺序 `[0]=B, [1]=G, [2]=R` 与显式请求的 `GE2D_FORMAT_S24_BGR` 严格对应。

### 3.3 版本、门禁与发布说明同步

- `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG="1.0.1R1beta94"`（带引号格式与原文件一致）。
- 新建 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta94`：首行沿用 beta93 确认后的格式 `DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta94（皮肤 2.0.0~rc171，dune-control 1.0.16，dune-features 1.0.11，dune-selftest v6.3）`（同时正文含 `Dune HD Pro Vision 4K 1.0.1R1beta94` 字样）；其余组件版本号不变；保留原 beta93 历史段落，故历史 R233–R245 对 `release-notes-${REL}` 的正向 token 断言全部继续通过。`release-notes-1.0.1R1beta93` 原文件未改。
- `tools/emby-r146/compile_check_all.sh`：新增 `P_R246` 置于 `P_R243` 与 `P_CMV40` 之间，同步存在性检查数组、25 补丁 `patch -p1 --fuzz=0 --batch` 应用序列、`compile_check.py` 的 `--patch` 列表及 `二十五个内置补丁`/`二十五补丁全量编译检查` 文案。`compile_check.py` 自动从补丁 124 的 `+++ b/` 解析出 `ScreenshotSurfaceAML.cpp` 与 `ScreenshotAML.cpp` 并用 `compile_commands.json` 同文件条目交叉编译，不会 SKIP。
- `scripts/smoke-test-dune`：
  - 历史补丁计数断言 `24 → 25`（共 5 处）、`compile_check_all.sh` 文案断言同步为二十五（9+7 处）、`options` 当前版本断言更新为 `1.0.1R1beta94`（8 处）、`release-notes` basename 断言更新为 beta94（1 处）。
  - 对“源码已升 beta94 但尚未 WB 构建、构建目录/target 仍是 beta93 产物”的镜像级版本匹配判据（镜像内 release-notes 版本、按 `$REL` 匹配的新升级包/固件包是否存在、镜像 `os-release` 版本）增加 `STALE_REL` 判断：仅当已构建镜像版本与 `REL` 不一致时记为合理 SKIP，一旦 WB 构建出 beta94 镜像（`IMG_VER == REL`）自动恢复严格 PASS/FAIL 检查，不放宽源码门禁。
  - 追加 R246 正向静态断言块：解析补丁 124 各文件的 `+`/`-` 行，真实检查 FBO 0 绑定/全屏 viewport/`GL_PACK_ALIGNMENT`/viewport 核对、mode 0 与全屏重绘临时设置及对应恢复项、blend func/scissor/render order 恢复、RAII guard；显式 `GE2D_FORMAT_S24_BGR`、`SET_WANTFRAME_FORMAT`、`lseek+read/EINTR`（新增行无 `pread` 且删除行含旧 `pread`）、`GET_FRAME` 三校验且在 `close` 前完成、`std::clamp` 与预乘混合公式；检查 25 补丁文件计数、123→124→dovi 文件名排序、`compile_check_all.sh` 顺序、beta94 options/release-notes 与本文档存在及关键内容。
- `tools/kodi-r243/test_volume_curve.py`：更新 `compile_check_all.sh` 中 `P_R243` 相邻数组断言（含 `P_R246`）及二十五补丁文案断言。

## 4. 复测命令与实测结果

以下命令均在仓库根目录 `/workspace/blu-ray-player-system-backup/CoreELEC-cpm` 实测执行（未运行 `scripts/image`、`scripts/build`、`mkimage`，未做完整固件编译）：

1. **25 补丁干净基线双重验证（额外独立目录复核）**：
   - 方法：从 `sources/kodi/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1.tar.gz` 全新 `--strip-components=1` 解包两份临时目录；基准 A 按序应用原 24 个补丁并核对无 `.orig/.rej`；B 复制自 A 修改两个 `.cpp`，用 `git diff --src-prefix=a/ --dst-prefix=b/ -U3` 生成补丁 124（共 7 个 hunk，`--- a/xbmc/...` / `+++ b/xbmc/...`）；第三份全新目录 C 按最终顺序（101…123 → 124 → dovi 共 25 个）逐个执行 `patch -p1 --dry-run --fuzz=0 --batch`、`git apply --check --whitespace=nowarn` 和真实 `patch -p1 --fuzz=0 --batch` 应用。
   - 实测结果：25 个补丁 `dry-run --fuzz=0` 与 `git apply --check` **全部 exit 0**，真实应用日志 **0 offset / 0 fuzz**，`.rej/.orig` 计数 **0**；C 中 `ScreenshotSurfaceAML.cpp`（CRLF 保持）与 `ScreenshotAML.cpp` 和 B 修改文件 `cmp` **逐字节一致**。
2. `bash tools/emby-r146/compile_check_all.sh`：
   - 实测结果：**exit 0**；干净基线 25 个补丁 `patch -p1 --fuzz=0 --batch` 全部应用成功，`.rej/.orig` = 0；`compile_check.py` 输出 `编译检查: 45/45 通过`（C/C++ 0 FAIL、0 blocking SKIP，仅跳过 30 个头文件/XML/po 非编译单元）；日志明确含 `=== 编译 xbmc/platform/linux/ScreenshotSurfaceAML.cpp ===`（同文件条目模板）`OK` 与 `=== 编译 xbmc/utils/ScreenshotAML.cpp ===`（同文件条目模板）`OK`，无未登记补丁导致的 SKIP。
3. `bash scripts/lint.sh -v`：
   - 实测结果：**exit 0**，汇总 `FAIL=0 SKIP=0`（Python `py_compile/pyflakes/flake8/pylint/black/mypy` 全 ok，51 个 py 文件；Shell `bash -n/dash -n/shellcheck` ok；C `cppcheck/clang-tidy/ASan+UBSan` 及 aarch64 cross+qemu 全 ok；皮肤 kdk `errors=0 warnings=0`）。
4. `bash scripts/smoke-test-dune`：
   - 实测结果：**exit 0**，`===== 结果: PASS=465 FAIL=0 SKIP=33 =====`（修改前基线为 PASS=472 FAIL=0 SKIP=29；SKIP 增量 4 条来自源码 beta94 尚未 WB 构建时镜像内 release-notes、`$REL` 升级包/固件包及 `os-release` 版本匹配判据合理 SKIP，构建 beta94 后自动恢复严格判定；新增 R246 正向断言块 PASS）。
5. `bash scripts/verify-kdk`：
   - 实测结果：**exit 0**，`errors=0 warnings=0 muted=0`。
6. 工作区与构建树完整性：
   - `git status --short`：仅以下 7 项，无 `.orig/.rej`、无构建产物混入，`kodi-114`/`kodi-120` 与 `release-notes-1.0.1R1beta93` 未改动：
     - ` M projects/Amlogic-ce/devices/Amlogic-ng/options`
     - ` M scripts/smoke-test-dune`
     - ` M tools/emby-r146/compile_check_all.sh`
     - ` M tools/kodi-r243/test_volume_curve.py`
     - `?? docs/fix/R246_screenshot_corruption_fix.md`
     - `?? projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta94`
     - `?? projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-124-r246-screenshot-capture-fix.patch`（大小 22241 字节）
   - `build.DuneHD-Amlogic-ng.arm-21/` 全程只读使用（`compile_check.py` 仅读 `compile_commands.json`，目标 `.o/.d` 写入 `mktemp` 临时目录，`trap` 自动清理）；`build.DuneHD-Amlogic-ng.arm-21/build/kodi-e0614*` 源文件与 `linux-fb3ddc*` 内核源未做任何修改。

## 5. 风险与回滚

- **兼容性风险**：
  - 截屏期间临时关闭 mode 2 合成改为同步 `DoRender()` 全屏重绘，仅持续一帧内的截屏重绘窗口，且受 `BeginRenderExclusion` 与 `GfxContext` 锁保护、RAII 恢复设置和 `MarkDirty()`；正常后续帧仍按原 `m_videoAsyncFullscreenOSD`（默认 2）与脏区算法渲染。代价是截屏瞬间主线程多做一次完整 GUI 绘制，耗时增加约一帧量级。
  - 显式设置 `GE2D_FORMAT_S24_BGR` 后，若内核 GE2D 在某特殊片源上颜色转换有误但宽高/格式/长度校验均符合，理论上仍可能混入色彩不准确的视频背景（不会破坏字幕形状，但色彩可能偏差）；`amvideocap` 的 ioctl 参数处理与 `SET_WANTFRAME_AT_FLAGS=0` 若与设备内核不一致会在设置/校验阶段失败并安全回退黑底。
- **回滚方式**（源码未提交，仅工作区改动）：
  1. 删除补丁文件 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-124-r246-screenshot-capture-fix.patch`；
  2. 将 `tools/emby-r146/compile_check_all.sh`、`scripts/smoke-test-dune`、`tools/kodi-r243/test_volume_curve.py`、`projects/Amlogic-ce/devices/Amlogic-ng/options` 用 `git checkout -- <file>` 恢复（或反向摘除 R246 段落）；
  3. 删除新增的 `release-notes-1.0.1R1beta94` 与本文档。不影响任何已发布补丁 114/120 或构建树。

## 6. 未覆盖（需真机验收清单）

本轮未构建固件，以下项目必须在刷入 beta94 固件的真机（Dune HD Pro Vision 4K / Amlogic-ng）逐项验收，每项截 1 张并跑自检：

1. **主界面截屏**：确认背景、图标、文字完整无错位（对照基线不退化）。
2. **播放中截屏（有字幕、无 OSD）**：播放 SDR/HDR10 各一段带内封或外挂字幕片段，在字幕显示时截屏；确认字幕位置正确、无横纵重复/彩条，背景为正确颜色视频画面（若视频层回退则允许干净黑底）或回退干净黑底，二者皆可接受但不能花屏。
3. **播放中截屏（有字幕 + 有 OSD，如按 OK/信息键唤出 OSD 与进度条）**：确认 OSD 半透明面板、文字、字幕同时位置准确、边缘不发黑发虚、无残影叠加。
4. **暂停截屏（分别测有字幕/无字幕，及暂停 OSD 打开/关闭）**：确认无灰白噪点、无左侧彩条，暂停图标完整。
5. **HDR / Dolby Vision（含双层 MEL/FEL 片源如可获取）截屏**：除检查不花屏外，重点核对视频背景颜色是否自然（验证 `GE2D_FORMAT_S24_BGR` 通道顺序与 DV 层捕获效果）；若回退为干净黑底 + 正确字幕亦判合格。
6. **非 16:9 片源（如 2.35:1 / 1.85:1 / 4:3）截屏**：确认黑边上下对称、画面不拉花、字幕在黑边位置正常。
7. **连续多次截屏与截屏后正常播放**：连续截 5 张（对应 `TakeScreenshot(..., sync=false)` 异步写盘路径）不崩溃、无内存泄漏导致的卡死；截屏后正常帧 OSD 动画/透明度无残留异常，`kodi.log` 可见 `CScreenshotSurfaceAML::Capture - captured 1920x1080`（或实际分辨率），无 `glReadPixels failed`。
8. **自检**：真机执行 `dune-selftest.sh`（或 KDK/设置内自检入口）确认既有项无新增 FAIL，并回传截屏 PNG 样本与 `kodi.log`。
