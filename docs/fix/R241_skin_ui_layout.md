# R241：皮肤 UI 布局加固（OSD 时间码、更多面板与全屏信息时间格式）

日期：2026-12-25
基线：`77816fba75`（R240，beta93 源码未 WB 构建）；本轮继续并入待构建 beta93，不新开 beta94
版本：固件 `1.0.1R1beta93`、`skin.bluray 2.0.0~rc170`（同版本并入）、内置补丁仍 23 个

## 一、用户反馈与截图证据

用户反馈皮肤 UI 存在布局瑕疵，点名“时间秒…”与“更多缺少一部分”，并要求先解决皮肤 UI 布局。复核 beta92 实屏截图 `screenshot00003.png`（1920×1080）与 rc170 源码：

1. **OSD 时间码被省略号截断**：截图左下 `00:00:...`、右下 `02:28:...`，秒数没有完整显示。
2. **OSD「更多」面板底部缺一块**：截图第 9 行「TinyPPI」落在 462 高玻璃底板之外，行背景透明且贴到底部。
3. **全屏信息/音乐 OSD 时间格式不统一**：`DialogFullScreenInfo.xml` 顶栏 `Player.Time`/`Player.Duration`/`Player.TimeRemaining` 与底部 `VideoPlayer.Duration`、`MusicOSD.xml` 时间行未显式指定 `hh:mm:ss`，不足 1 小时会显示为 `mm:ss`，与 VideoOSD / 进度条拖动页不一致。

## 二、根因分析

- `VideoOSD.xml` 使用 `font12`（fzltdhk.ttf，size 24）。用同字库实测 `00:00:00` 文本宽度为 **111.9px**；R238 把标签从 110 加宽到 118，虽勉强可容纳，但只剩 ~6px 余量，任何字体度量/边框偏差都可能再次截成省略号；且深色底片原仅 134px，视觉上两侧贴边。
- 「更多」面板 R238 已在 `grouplist id=70103/70105` 补 `<itemgap>0</itemgap>`，消除了 Kodi 默认 `buttonGap=5` 导致的 9 行总高 502px > 462px 溢出；本轮复核确认该修复对全部 8 种（播放列表/碟片菜单/TinyPPI）组合及 LiveTV 组合的底板高度（416/462/508/554）与 4 张边框图尺寸一致，不需要改结构。
- `DialogFullScreenInfo.xml` 与 `MusicOSD.xml` 三处时间标签仍使用无格式参数的默认 `TIME_FORMAT_GUESS`：不足 1 小时输出 `mm:ss`，且与 OSD 的 `hh:mm:ss` 不一致。

## 三、修复内容

- `VideoOSD.xml`：
  - 左右时间码底片 `w=134 → 148`，左边 `x=224 → 210`、右边保持 `x=1562`（右缘 1710，左右屏边距均为 210px，距进度条 12px）；
  - 左右时间标签 `w=118 → 132`，左边 `x=232 → 218`、右边保持 `x=1570`；底片与标签各留 8px 内边距，`00:00:00`/`99:59:59` 约 112px 均有 ≥20px 余量，不再出现 `00:00:...`；
  - 保留 R238 的 `itemgap=0` 与更多面板 416/462/508/554 八组高度/边框逻辑。
- `DialogFullScreenInfo.xml`：顶栏三处改为 `Player.Time(hh:mm:ss)` / `Player.Duration(hh:mm:ss)` / `-Player.TimeRemaining(hh:mm:ss)`；底部元数据 `VideoPlayer.Duration(hh:mm:ss)`。150px 标签对 107px 文本、158px 标签对 `-99:59:59` 124px 文本均有余量。
- `MusicOSD.xml`：时间行改为 `Player.Time(hh:mm:ss) / Player.Duration(hh:mm:ss)`。
- 既有 `DialogSeekBar.xml`、`VideoFullScreen.xml` 已使用 `hh:mm:ss`，无需改动。

## 四、改动文件

- `packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogFullScreenInfo.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MusicOSD.xml`
- `packages/mediacenter/kodi-theme-bluray/files/changelog.txt`
- `packages/mediacenter/kodi-theme-bluray/files/addon.xml`
- `scripts/smoke-test-dune`（追加 R241 布局断言）
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta93`、`README.md`

## 五、验证结果（离线，本机）

- `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray`：全部 PASS（xml 81 / info 129 / var 92 / include 570 / texture 485 / po 260 / localize 352 / focus 203，失败 0）。
- `python3 scripts/verify-skin-clean.py --root packages/mediacenter/kodi-theme-bluray`：PASS。
- `python3 scripts/skin_button_contract.py`：PASS（78 checks）。
- `bash scripts/smoke-test-dune`：PASS=351 FAIL=0 SKIP=113（SKIP 为未构建镜像/真机的既有镜像级判据；R241 新增块 PASS）。
- 修改文件 XML 全部可被 ElementTree 解析；无新增皮肤字符串/贴图/include/variable，无版本漂移。
- 真机验证待 WB 构建 beta93 后确认：OSD 左下/右下完整显示 `hh:mm:ss`；打开「更多」第 9 行 TinyPPI 在玻璃底板内且不透明；信息键顶栏时间均含小时位到秒；音乐 OSD 时间同步到秒。

## 六、未验证项

- 尚未在真机/TV 实屏上截图复核（本环境无 Kodi 运行态）；已完成源码、字体度量与静态门禁验证。
- beta93 尚未 WB 构建；需把本皮肤修订随 beta93 一起打包（版本仍 rc170）。

## 七、复测与推送日志

- 2026-12-25 完成 Python 全家桶（py_compile/pyflakes/flake8/pylint/black/mypy/ruff）、XML 全家桶（88 个自研 XML + Ant Xerces + skin_audit/verify-skin-clean/button contract）、Ant 全家桶（validate/audit/kdk/lint）、Shell 全家桶（bash -n/dash -n/shellcheck）与 kdk 官方校验复测，全部 PASS；完整结果见 `docs/fix/R241_checks_push_log.md`。
- 本机缺失的 `aarch64-linux-gnu-gcc/qemu-aarch64` 与 `dtc` 在额外复测中明确记 SKIP，不计为通过项。
