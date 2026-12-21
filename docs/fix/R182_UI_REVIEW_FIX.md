# R182 界面评审文档复测修复 · OSD 安全距 / 逐级返回 / 亮背景对比度

日期：2026-12-21　分支：`coreelec-21-cpm`　皮肤版本：`2.0.0~rc148`　dune-control：`1.0.9`

依据 DeepSeek 分享文档对合成预览的评审逐项对照真实皮肤/脚本源码复核。文档属界面评审意见，不是功能规格；本轮只修真实缺陷，不改已验收的 R179/R180 视觉规格，不恢复任何已被 R181 清理掉的重复定义。

## 1. 文档问题逐项复核

| 文档条目 | 真实代码复核结论 | 处理 |
|---|---|---|
| ① 播放底栏“上一集/下一集”配电影时长、模式冲突 | **预览假数据，代码无此问题**。VideoOSD 槽 1/3/5 已按 `VideoPlayer.Content(episodes)` 动态切图标、标签与动作：电影=快退/快进+音轨，连续剧=上一集/下一集+选集；电影/暂停态标签由 `OSDPrevLabelVar/OSDNextLabelVar/OSDSelectLabelVar/OSDPlayLabelVar` 切换 | 不改交互；smoke 新增 27g 展开断言锁定动态槽与四组标签变量 |
| ② OSD 呼出时字幕需上移 | **皮肤层不可实现**。Kodi 字幕由核心渲染层绘制，本皮肤 VideoFullScreen/VideoOSD 无 subtitle 控件接口；强行改全局 subtitle.verticalposition 会影响所有播放态 | 不改核心/脚本；真机用 Kodi 字幕垂直位置/手动偏移设置验收 |
| ③ “更多”菜单底部贴进度条 | **真实 bug**。原 70102 顶 y=318、最大高 554 → 底 872，压住 SeekProgress(y=828..836) 44px | 70102 上移 `318→250`，最大底 804，距进度条上沿整 24px；画质子面板 70104 同步 `480→412`（LiveTV 320、播放列表 458） |
| ④ 返回键应严格三级 | **真实 bug**。原 `osdback` 把画质三档 70031..70033 一并送回 70002，直接跳过“更多”菜单 | `default.py` 分离 `OSD_QUALITY_IDS`：画质三档先回 `70013`，更多浮层回 `70002`，主栏再 `Dialog.Close(all,true)`；纯播放 back 仍停播回库 |
| ⑤ TinyPPI 开发感命名 | 属可选命名建议；TinyPPI 为既有插件入口且用户习惯该名称 | 不改 |
| ⑥ OPPO 蓝背景偏亮/顶部文字对比低 | **真实问题**。蓝主题 menu_blue.png 碧海顶部偏亮 | 新增 `MenuBgScrimVar`：蓝主题/menu.bg_theme=1 为 `33000000`（20% 冷黑），黑金/自定义透 `00000000`；GlobalBackground 背景图后叠全屏 solid 压暗，海报与底部渐变不受影响 |
| ⑦ 海报焦点框不明显 | 已有实现：focusedlayout 4px 图标 `focus.png` 描边 + `ThemePosterFocusVar` 主题染色（青绿/亮金）+ 标题年份高亮 | 复核通过；smoke 新增 27h 锁定 |
| ⑧ 排序弹层遮挡第 5 卡 | 已有实现：R180 弹层焦点守卫 23/9101..9108、离开复位 | 复核通过；27f 回归锁定 |
| ⑨ 预览假年份/占位数据 | 仅为预览演示数据，真实皮肤取 MediaInfo/ListInfo | 不改 |
| ⑩ 页内 tab / 卡片缩放 / Atmos 新角标 | 属可选增强，会改动已验收布局与角标体系 | 不纳入本轮 |
| ⑪ 角标与入口 | 已有 4K/DV/HDR10/HLG/SDR/声道/观看进度角标；电影/剧集/收藏/115 入口在首页导航与媒体库根 | 复核通过；27h 锁定角标关键条件 |

## 2. 硬编码检查

- 全 skin 1080p XML 直接 8 位 ARGB 字面量共 **6 处**，均为有意语义常量：`DialogBusy FF0E2F57`（OPPO 起播蓝底）、`DialogFullScreenInfo D9000000`（信息页遮罩）、`DialogVideoInfo 90000000/A0000000`（海报遮罩）、`Includes.xml FFFFFFFF`（白色焦点/字幕）、`MyVideoNav 4D000000`（海报底遮罩）。
- 本轮新增逻辑零新增魔法值：压暗色收口为 `MenuBgScrimVar`；OSD 焦点 id 收口为 `OSD_MAIN_FOCUS_ID/OSD_QUALITY_ROW_ID/OSD_QUALITY_IDS`；安全距用显式坐标注释与 smoke 不等式校验。
- `git diff --check` 无尾随空格/冲突标记。

## 3. 改动文件

- `packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`：70102/70104 安全距上移与注释同步。
- `packages/mediacenter/kodi-theme-bluray/files/1080p/Variables.xml`：`MenuBgScrimVar`。
- `packages/mediacenter/kodi-theme-bluray/files/1080p/Includes.xml`：GlobalBackground 压暗层。
- `packages/mediacenter/kodi-theme-bluray/files/{addon.xml,changelog.txt}`、`package.mk`：版本 rc148、更新日志。
- `packages/mediacenter/kodi-theme-bluray/keymaps/zz-bluray-playback.xml`：返回层级注释更新。
- `packages/addons/script/dune-control/{default.py,addon.xml,package.mk}`：逐级返回与具名常量、版本 1.0.9。
- `scripts/smoke-test-dune`：27c/27d 安全距、R131 压暗变量、osdback 分层单测、27g 动态槽、27h 角标/焦点复核、版本断言 rc148/1.0.9。
- 版本/文案：皮肤 `<news>` 顶部新增 rc148 并删最旧 rc138（总长 1424≤1500）；dune-control en/zh changelog 顶部新增 1.0.9；smoke 全部 1.0.8→1.0.9、rc147→rc148 预期同步。

## 4. 复测结果（两轮完整复测）

| 门禁 | 第 1 轮 | 第 2 轮 |
|---|---|---|
| ant `validate audit kdk lint` | BUILD SUCCESSFUL；kdk errors=0 warnings=0 muted=0；audit 9 项全过；FAIL=0 SKIP=2（仅缺少交叉工具链项） | 同左，BUILD SUCCESSFUL |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1；Python py_compile/pyflakes/flake8/pylint/black/mypy 全过；Shell bash -n/dash -n/shellcheck 全过；C cppcheck/clang-tidy/ASan 8 组全过，仅 aarch64 交叉 ASan 缺工具链 SKIP | 同左，FAIL=0 SKIP=1 |
| `python3 scripts/verify-skin-clean.py` | PASS：include 53、variable 无死项、id 无重复、media 100 全引用、内联按钮 0、kdk-ignore 0、字体完整、版本一致 | PASS |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） | PASS（78 checks） |
| `skin_audit.py` | 9 项全过（xml/info/var/include/texture/po/localize/version/focus） | 9 项全过 |
| `bash scripts/smoke-test-dune` | PASS=293 FAIL=0 SKIP=112 | PASS=293 FAIL=0 SKIP=112 |

说明：112 条 SKIP 为镜像/构建产物级判据，本机无 `build.DuneHD-Amlogic-ng.arm-21/image` 与 target 包时按既定策略跳过。首轮预跑 27h 曾因 grep 基础正则把 `[ThemePosterFocusVar]` 当字符类产生假失败，已改 `grep -Fq` 后两轮完整复测全绿。真机还需验证：压暗后蓝主题主观观感、遥控逐级返回手感、字幕偏移设置。
