# R231：beta82 影片根页点击无反应、空“已观看 / %”与默认图标缺失修复（beta86）

## 现象与日志证据

- 用户回传 23:00 电视照片：`MyVideoNav`「影片」根页仅 3 项（文件 / 播放列表 / 视频插件），右侧每行显示“已观看”和只有 `%` 的空百分比，列表无图标；按 OK 进入三项均无反应。该 23:00 截图不在上传日志时间范围内（日志最晚 21:40:01），因此没有对应时刻的 `GetDirectory` 记录。
- 但在 `kodi_crashlog_20261223213837.log`（PID 4238，21:23:29–21:38:06）中，`MyVideoNav.xml`（window 10025）三段日志区间共 31 次 `Select`，其中 26 次没有任何后续 `GetDirectory` / 窗口初始化 / 弹窗 / 播放 / error：21:30:47–21:31:16 18 次（2 次有目录动作、16 次静默）；21:32:47–21:33:03 进入 `library://video/files.xml` 共 8 次（1 次有目录动作、7 次静默）；21:33:20–21:33:38 进入 `videodb://movies/titles/` 共 5 次（2 次有目录动作、3 次静默）。与“点击无反应、日志无 error”一致。
- 同一日志出现 21 种 `CGUITextureManager::GetTexturePath: could not find texture 'Default*.png'`（共 150 次，如 DefaultFolder 42、DefaultFolderBack 19、DefaultHardDisk 16、DefaultFile 10、DefaultAddSource 9、DefaultAddonVideo/VideoPlaylists/TVShows/Movies 各 7）。皮肤 `skin.bluray/media` 下没有 `Default*.png`，`CLibraryDirectory`/`CSourcesDirectory` 又通过 `HasTexture` 判断才设置 `art("icon")`，因此根列表图标为空。

## 根因

1. **点击被 `Action(Info)` 吞掉（P1，主因）**
   - `MyVideoNav.xml` 的 list `id=50` 与 panel `id=51` 均设置 `<onclick>Action(Info)</onclick>`。
   - R185 补丁 `kodi-105-video-nav-info-click.patch` 让普通 list/panel 在 `CGUIBaseContainer::OnClick()` 中执行 `m_clickActions` 并直接 `return true`，但只排除了 `IsParentFolder()`。
   - `CGUIWindowVideoBase::OnMessage()` 处理 `ACTION_SHOW_INFO` 时无条件调用 `OnItemInfo(iItem)` 并 `return true`，忽略返回值。
   - 根页「文件 / 播放列表 / 视频插件」是 `library://video/*.xml` 的虚拟目录项：没有 `AddonInfo`、没有 `VideoInfoTag`、不是 `videodb://`，`OnItemInfo()` 的既有前置条件也未覆盖，最终落入无信息/无 scraper 分支（或静默返回 false），不会执行 `OnSelect()` 的目录进入逻辑；点击被吞掉后也没有 error 日志。
2. **空“已观看 / %”标签（P2）**
   - `Includes.xml` 的 `MediaListItemContent` 使用 `<visible>!String.IsEqual(ListItem.PercentPlayed,0)</visible>` 与 `<visible>!String.IsEqual(ListItem.PlayCount,0)</visible>`。虚拟根/文件夹的标签为空时比较结果仍为真，于是显示 `%` 和“已观看”但没有数值。
3. **默认图标缺失（P2）**
   - 皮肤未打包 Kodi 运行时按名称查找的 `Default*.png`；日志中 21 种缺失，根列表与若干对话框/来源页图标为空并产生 150 行 warning。

## 源码修复

### 1. Kodi 补丁 117：`kodi-117-r231-video-nav-click-fallback.patch`

- 修改 `xbmc/video/windows/GUIWindowVideoBase.cpp`：
  - 新增匿名命名空间判定 `IsVideoNavigationItem(const CFileItem&)`：
    - 直接返回 true：父目录 `IsParentFolder()`、`m_bIsShareOrDrive`、`add`/`sources://add/`、非 `.strm` 播放列表；
    - 排除（继续由 `OnItemInfo` 处理）：`HasAddonInfo()` 插件条目、`HasVideoInfoTag()` 数据库对象/视频版本、`IsVideoDb()` 剧集/电影集等视频库节点；
    - 其余 `IsLibraryFolder()`（`library://` 虚拟根）或普通文件夹返回 true，按默认导航处理。
  - `OnItemInfo()` 顶部改为 `if (IsVideoNavigationItem(fileItem)) return false;`，不再对虚拟根/目录显示“无信息”弹窗或做无意义查找。
  - `OnMessage()` 的 `ACTION_SHOW_INFO` 分支：`OnItemInfo()` 返回 true 时保持原行为；返回 false 且当前条目为导航项时记录 debug 日志
    `CGUIWindowVideoBase::OnMessage: Action(Info) on navigation item '...', falling back to default select`
    并调用 `return OnSelect(iItem);` 执行与默认点击一致的目录进入/播放列表/插件/添加源逻辑。URL 使用 `CURL::GetRedacted()` 脱敏。
- 视频条目、剧集/电影集、插件条目仍走 `Action(Info)` 进入详情页；`Action(Info)` 失败且非导航项时维持原来的 `return true`，不误触发播放。
- 顺带修正 `kodi-110-r215-emby-fastvfs-playback.patch` 的 `VideoPlayer.cpp` hunk #2 尾随上下文为 3 行（只改 patch 上下文，不改代码语义），使 GNU patch 2.7.6 在 `--fuzz=0` 下能够真正按序应用全部 18 个补丁；此前该 hunk 只有 1 行尾随上下文会触发 `Hunk #2 FAILED`。

### 2. 皮肤 rc169（`skin.bluray 2.0.0~rc169`）

- `files/1080p/Includes.xml`：
  - `MediaListItemContent` 图标 `<texture>` 增加 `fallback="icon_video.png">`；
  - 百分比标签可见条件改为 `Integer.IsGreater(ListItem.PercentPlayed,0)`；
  - 已看标签可见条件改为 `Integer.IsGreater(ListItem.PlayCount,0)`，空值/0 不再显示空 `%` 或误显示“已观看”。
- `files/media` 补齐 33 个 `Default*.png`（128×128 透明底白色图标，自绘无外部素材）：日志命中的 21 个（Folder/FolderBack/HardDisk/File/AddSource/AddonVideo/Movies/VideoPlaylists/TVShows/Network/Video/IconInfo/Genre/MovieTitle/Year/Actor/Director/Studios/Country/Tags/VideoVersions）另加视频/来源页常见 12 个（PartyMode/Playlist/MusicVideos/Sets/DVDRom/DVDFull/Bluray/RemovableDisk/RecentlyAddedMovies/RecentlyAddedEpisodes/InProgressShows/CDDA）。
- `files/1080p/MyVideoNav.xml` 保留两个 `<onclick>Action(Info)</onclick>`，仅补充 R231 注释说明由补丁 117 回退；R185 门禁不变。
- `scripts/verify-skin-clean.py` 增加 `KODI_DEFAULT_ICONS` 运行时资产白名单，避免默认图标被误判为未引用死文件。

### 3. 自检 v5.8 / 门禁

- `dune-features 1.0.5 → 1.0.6`；`dune-selftest.sh v5.7 → v5.8`，新增 20k：
  - 20k-1 检查安装树 `skin.bluray/media` 33 个 `Default*.png` 存在且非空；
  - 20k-2 检查 `Includes.xml` 使用 `Integer.IsGreater(...,0)` 且不含旧 `!String.IsEqual(...,0)`；
  - 20k-3 用 `strings kodi.bin` 检查 R231 回退日志字面量已编入；
  - 20k-4 检查本次 `kodi.log` 无 `could not find texture 'Default` missing texture。
- `tools/emby-r146/compile_check_all.sh` 扩展到 18 个补丁（101.50→116→117→dovi-cmv40）；`scripts/smoke-test-dune` 增加 R231 正/负 mock 与源码门禁；版本 `1.0.1R1beta86`。

## 影响范围与边界

- `MyVideoNav` 根页虚拟节点、文件模式文件夹、播放列表、来源/添加源、插件目录恢复默认点击导航；非文件夹视频与数据库对象仍进入详情页。
- 普通目录点击不再尝试 `OnItemInfo` 弹窗/刮削探测，进入目录由 `OnSelect()` 负责。
- 补丁 117 仅影响视频窗口的 `ACTION_SHOW_INFO` 回退；未改变 R185 容器 clickActions 对其他 action 的处理。
- 默认图标为白色透明 PNG，沿用皮肤现有图标着色/列表显示方式；不含外部版权素材。

## 验证记录（2026-12-24，本地源码门禁）

- **18 补丁零 fuzz 应用**：在干净 Kodi `e0614d7a6713369bbcfe42152223f1cdaec3dbf1` 基线上按 101.50→116→117→dovi-cmv40 顺序执行 `patch -p1 --fuzz=0 --batch`，18/18 应用成功，`.rej/.orig` 为 0；补丁 110 的 `VideoPlayer.cpp` hunk #2 上下文补齐后不再失败。
- **皮肤与 UI**：`verify-skin-clean.py` PASS（include 58、media 150 全部被引用，含 33 个 `KODI_DEFAULT_ICONS` 白名单）；`skin_audit.py` 全项 PASS（xml/info/var/include/texture/po/localize/version/focus）；`skin_button_contract.py` PASS（78 项）；`verify-kdk --strict` errors=0 warnings=0；`smoke-test-dune` 中 R231 正/负 mock 与文档门禁 PASS。
- **自检 mock**：`dune-selftest.sh v5.8` 在 mock 根上正/负向验证 `20k` 四项（默认图标缺失、旧观看标签条件、kodi.bin 无回退标记、kodi.log 有 missing texture 均能 FAIL；修复后均 PASS）；`sh -n` 通过。
- **全量本地门禁**：`lint.sh -v` FAIL=0 SKIP=1（缺 aarch64 交叉编译工具链，Python/Shell/C/KDK 全 PASS）；`ci-local.sh` FAIL=0 SKIP=7（缺构建产物/交叉工具链，smoke 内嵌 PASS）。`audit-extra-scope.sh` 因本机缺 `python3 -m ruff` 模块与 PATH 无 `dtc` 记 FAIL=2 SKIP=3，使用 `/home/user/.local/bin/ruff`（FE9 全 PASS）与 `/home/user/.build/dtc`（R219 六处 DTB 反编译核验 OK）手动等价复测 PASS。
- **compile_check_all.sh**：仓库本机无 `sources/kodi` 基线 tar 与含 `compile_commands.json` 的构建目录，脚本按设计 SKIP exit 3；已用权威基线 tar 手动完成 18 补丁零 fuzz 应用验证，真实 Kodi 编译仍需 WB 构建机执行。
- `smoke-test-dune`：开发机 `PASS=337 FAIL=0 SKIP=113`（SKIP 为未构建镜像级判据）。
- **尚未在 WB 构建镜像，也未真机复测**；beta85（R230 截屏/关机）与 beta86（R231 点击/UI）均需构建后真机验收。

## 真机复测要点

1. 进入「影片」根页：列表应显示文件夹/播放列表/插件等图标；右侧不再出现空 `%` 或“已观看”。
2. 依次聚焦「文件」「播放列表」「视频插件」按 OK：均应进入对应列表；在源/文件夹层级按 OK 正常进入下一级，返回键正常回上级。
3. 进入电影/剧集条目按 OK：仍进入详情页（12003），播放按钮按 OK 正常播放；检查 debug 日志中上述回退标记仅在导航项出现。
4. 检查 `kodi.log` 无 `could not find texture 'Default*.png'`。
5. 同步验收 beta85/R230：播放/暂停截屏无彩条/噪点，设置关机/重启一次成功，无 `_ctypes.so` crashlog；`dune-selftest v5.8` 应为 `FAIL=0`，20k 四项 PASS。
