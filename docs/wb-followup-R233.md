# WB 交接：R233 / 1.0.1R1beta88 构建与真机验证

## 交付口径

- 目标版本：`1.0.1R1beta88`
- `dune-features`：`1.0.8`（`dune-selftest` v6.0）
- 皮肤：`skin.bluray 2.0.0~rc169`（本轮无改动）
- Kodi 内置补丁：21 个（`kodi-101.50-...` 至 `kodi-118-...` + 新增 `kodi-119-r233-video-group-nav-fallback.patch` + `kodi-120-r233-screenshot-delete-array.patch` + `kodi-dovi-cmv40-compat.patch`）
- 本机无交叉编译环境，**beta88 未构建、未真机验证**；beta83–beta88 的修复需在同一镜像中一并验收。

## 构建前检查

1. 确认 Kodi 源码基线为 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1`，按 `tools/emby-r146/compile_check_all.sh` 顺序应用 21 个补丁，要求 `--fuzz=0 --batch` 全部成功且无 `.rej/.orig`。
2. 检查 `packages/addons/script/dune-features/package.mk` 为 `1.0.8`、`projects/Amlogic-ce/devices/Amlogic-ng/options` 为 `1.0.1R1beta88`。
3. CoreELEC 构建日志确认 `dune-selftest.sh`、`IScreenshotSurface.h`、`Picture.cpp`、`GUIWindowVideoBase.cpp` 均参与编译/打包，0 error；建议对 Kodi 目标做一次 `-Werror` 级别的编译检查（至少确认补丁 119/120 无编译警告）。
4. 打包后校验镜像内：
   - `/usr/share/kodi/addons/script.dune-control/` 版本与 `service.py`；
   - `/usr/share/kodi/addons/script.tinyppi/` 含 0005/0006 行为；
   - `/storage/.kodi/addons/skin.bluray/` 为 `2.0.0~rc169` 且含 33 个默认图标；
   - `/etc/sources.xml` 或内置 `sources.xml` 空标签修复生效；
   - dune-selftest 脚本头为 `SELFTEST_VER="6.0"`。

## 真机验收清单（beta83–beta88 累计）

### 真机必测（本轮与上轮核心）

1. **关机链路**（R230 补丁 115）：主界面关机/重启各 3 次，确认正常退出无 SIGSEGV，`kodi.log` 有 `R217_SHUTDOWN ## done`/Application stopped 后进程退出；若 Powerdown/Reboot 失败应看到回退 `Stop` 且不卡死。
2. **截屏/花屏**（R230 补丁 114 + 补丁 120）：播放 HDR/DV 视频时暂停截屏、切 OSD 菜单、播放中多次截图；确认无黑屏、无花屏、无 `mismatched-new-delete`/ASan 异常（如启用 ASan）。
3. **影片根页/分类导航点击**（R231 补丁 117 + R233 补丁 119）：
   - 根页“文件/播放列表/视频插件”逐项点击可进入对应页面，不再吞点击；
   - 影片库进入“类型/地区/年份/演员/导演/专辑/艺术家/标签”等分类目录，按 OK 应正常进入筛选列表或打开对应影片，不得出现空详情页/无反应；
   - 进入“电影集（set）”应保留原详情页；打开影片详情/季/单集/音乐视频仍正常；
   - 如开启“Show video versions as folder”，点击视频版本条目应能播放/选择版本，不再无反应。
4. **观看标签与默认图标**（R231 皮肤 rc169）：根页右侧不再出现空 `%` 或“已观看”裸标签；Default 图标无缺失、无 150 次 `Default*.png` 缺失日志。
5. **TinyPPI 8099**（R229 + R233 selftest v6.0）：
   - 全新 profile 默认 `web_enabled=true`，启动日志出现 `TinyPPI: dashboard listening on`，8099 可访问；
   - 旧 profile 首次启动迁移为 true 并生成 `.dune_web_default_v1`；
   - 在设置页手动关闭后重启：8099 不监听属预期；`dune-selftest` 20j-6 应显示 `[INFO] R229 TinyPPI 8099用户配置/监听`，不得 `[FAIL]`。
6. **R228/R232 日志降噪**：
   - 播放/切歌/看直播时不再出现 `Player.GetItem failed: Invalid params`；
   - 不再出现 `JSONRPC: Value does not match any of the enum values`/`Array element at index` 日志刷屏（464 级降至 0）；
   - 不再出现 `CLibInputKeyboard::GetRepeat - could not get key repeat for event0...`（Function not implemented）；`delay:` debug 行可保留；
   - 不再出现 `CMediaSourceSettings: <programs>/<files>/<games> tag is missing...`；
   - 不再出现 FastVFS HTTP 外部字幕目录扫描导致的 404 噪声；
   - 引导向导/插件安装日志不再出现空 `lang_new` 导致的 `InstallAddon` 报错。
7. **R228 UI 修复**：插件信息页长简介不裁切、设置说明布局正常、OSD“更多”末行不被面板下沿裁切。

### 日志采集与脱敏

- 采集 `kodi.log`、`kodi.old.log`、`kodi_crashlog_*.log`、`dune-control.log`、`dune-selftest` 报告、`dmesg`；如需 ASan/valgrind 结果一并提供。
- 对外转发前脱敏序列号、MAC、令牌/签名 URL、默认 Web 口令。

## 回归与回滚

- 若补丁 119 出现分类导航回归：最小回退为移除 `kodi-119` 并重建；同时保留补丁 117 的根页/播放列表回退。
- 若补丁 120 在交叉编译中因 `IScreenshotSurface.h` 头文件依赖编译失败：检查是否包含 `<cstddef>`/`new[]` 声明，不改变 `delete[]` 语义；不要退回标量 `delete`。
- 若 TinyPPI 自检误报仍存在：采集 `dune-selftest` 输出与 `settings.xml`（脱敏）复核 `_ttp229_user_off` 判定。