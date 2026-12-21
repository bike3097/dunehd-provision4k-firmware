# WB 交接：beta72 重编与 R192/R193/R194 合入验收（R193）

日期：2026-12-21  
固件目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc155`，含 R193 + R194 复核补丁）
关联文档：`docs/fix/R193_OSD_DETAIL_SEARCH_MONITOR_FIX.md`、`docs/fix/R194_osd_default_white_rootfix.md`、`docs/wb-followup-R192-iso-playback.md`、`docs/fix/patches/R192-iso-playback.patch`

## 一、WB 需要做的事（按顺序）

1. **拉取最新源码**：仓库 `dunehd-provision4k-firmware` 分支 `coreelec-21-cpm`，包含 R193 + R194 提交（版本 `beta72` / 皮肤 `rc155` / kodi package.mk / filteredmovies package.mk / smoke / 文档等）。
2. **确认 R192 Kodi C++ 补丁仍在构建树中**：`docs/fix/patches/R192-iso-playback.patch`（`DVDInputStreamBluray.cpp` PSR15 音频能力、`ActiveAreaDetector.cpp` ISO 跳过边角扫描、`RenderManager.cpp`；R192 对本仓库 FastVFS 403 重试的修改已在 R192 提交中）。如构建树尚未合入，执行：
   ```bash
   patch -p1 --dry-run < docs/fix/patches/R192-iso-playback.patch
   patch -p1 < docs/fix/patches/R192-iso-playback.patch
   ```
3. **clean 重编 beta72 镜像**（必须 clean，或至少完整重编 kodi / kodi-theme-bluray / kodi-addon-filteredmovies 及其 manifest 注入阶段）：
   - R192 属于 Kodi C++ 改动，必须重新编译 `kodi`；
   - R193 修改了 `kodi/package.mk` 的 addon-manifest 注入与 `kodi-addon-filteredmovies/package.mk` 的 `makeinstall_target()`，不要只替换皮肤包；
   - 皮肤 `kodi-theme-bluray` 含新增 `media/osd_row_focus.png`，确认打进镜像。
4. **构建后核对产物（任一不满足即阻断发布）**：
   - 镜像内 `/usr/share/kodi/system/addon-manifest.xml`（或对应 manifest 路径）包含 `<addon>plugin.video.filteredmovies</addon>`，且**不带** `optional` 属性；
   - 镜像内 `/usr/share/kodi/addons/plugin.video.filteredmovies/lib/common.py` 的 `ADDON_PATH` 为 `xbmcaddon.Addon(ADDON_ID).getAddonInfo("path").rstrip("/") + "/"`，不含 `special://home/addons/`；
   - 皮肤 `addon.xml` 版本 `2.0.0~rc155`，`media/osd_row_focus.png` 存在；`1080p/Defaults.xml` 的 button / togglebutton / radiobutton 使用空 `<texturenofocus></texturenofocus>`（不得残留 `colordiffuse="transparent">solid.png`）；
   - 版本文件 / `release-notes-1.0.1R1beta72` 与镜像 tag 一致。
   - 参考本地门禁：`scripts/smoke-test-dune`（PASS=301 FAIL=0 SKIP=112）、`scripts/verify-kdk --strict` ×2（0/0/0）、`verify-skin-clean.py`（含透明贴图误用 0）、`skin_button_contract.py`、`scripts/lint.sh -v`（FAIL=0 SKIP=1）。WB 在带完整构建产物/依赖环境应补跑 `ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint`、`scripts/verify-addon-filteredmovies` 与镜像级 smoke 判据（本机无 ant / 无离线源码包 / 无镜像产物，对应项 SKIP）。
5. **发布记录**：按既有 beta 发布流程保存构建日志、镜像 SHA-256、manifest/common.py/皮肤校验输出、smoke/kdk 原始 stdout 与退出码（参考 R191 要求，避免 summary-only）。
6. **DuneRemote v1.3.7 交付**：APK 不随固件镜像构建，已产出 `DuneRemote/apk/DuneRemote-v1.3.7.apk`（SHA-256 `eff1e1667812fbe1720ed15f72b6e554c0afe311d7a88973d0ea07ed63a41596`，versionCode 19 / versionName 1.3.7，v2 签名 `CN=Dune Remote` SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`），请同步到 DuneRemote 发布目录/站点并提供下载；变更说明见 `DuneRemote/apk/CHANGELOG.md`、`DuneRemote/docs/v1.3.7-ISO播放监控媒体信息补齐修复报告.md`。

## 二、设备侧临时状态与清理

R193 真机验证时在测试设备 `192.168.1.13` 上留了 home overlay（beta71 系统分区只读，用来验证修复后的 filteredmovies）：

```bash
rm -rf /storage/.kodi/addons/plugin.video.filteredmovies
rm -f /storage/screenshots/screenshot00000.png   # 0 字节遗留文件
systemctl restart kodi
```

刷入 beta72 后该 overlay 会遮蔽系统预装的新插件，**务必在刷机后首次启动前或首次启动后立即删除**；删除后确认 `/storage/.kodi/addons/` 下不再有 `plugin.video.filteredmovies`，由 `/usr/share/kodi/addons/` 提供。

## 三、beta72 真机验收清单

### A. 本轮（R193 + R194）

1. **OSD「更多 / 画质」**：播放视频呼出 OSD → 打开「更多」→ 上下移动焦点；预期未选中行真正透明（绝无整条白底）、白字清晰可读，选中行为与底栏一致的白细框；「画质」与海报墙排序列表同样样式统一（排序未选中项左侧不再出现白块）。
2. **详情页长简介**：打开《人生开门红》或其他简介超过三行的影片 → 进入 12003 详情页 → 等待约 2.5 秒后简介自动平滑上滚（约 1.2 秒/行），能看到完整最后一行并在停留后循环。
3. **详情页搜索**：进入任意影片详情页 → 选「搜索」→ 应进入 FilteredMovies T9 检索窗口（不是退回海报墙）；顺便验证 OSD 字幕/音轨按钮仍打开插件面板。
4. **DuneRemote 监控页**：安装 `DuneRemote-v1.3.7.apk` → 播放 ISO → 切「监控」页 → 视频编码/分辨率/帧率不再为 `—`（例如 `H264` / `1920×1080` / 帧率，或至少编码与分辨率有值）；音频/声道/字幕保持正常。

### B. R192 遗留（需 beta72 重编后复测）

5. Emby 直出 ISO 起播有声音（6 条音轨可选，默认 TrueHD Atmos 8ch）。
6. ISO 播放中 OSD 导航可呼出并上下左右移动焦点。
7. 播放 91 GB ISO 不再卡顿/停住（ActiveAreaDetector 扫描线程不再争抢带宽）。
8. 播放中 CDN 签名过期 403 后可自动恢复，不永久挂起。

## 四、已知边界/非阻断

- 若个别 ISO 的 `currentvideostream` 与 Kodi `VideoPlayer.VideoFPS` 标签均未提供帧率，DuneRemote 帧率仍可能显示 `—`，属 Kodi 无数据；编码/分辨率应能显示。
- 本机 VM 缺少 `ant` 与 aarch64 交叉 ASan 工具链，相关门禁在 WB 环境补跑；其余静态/单测/构建门禁全部通过。
