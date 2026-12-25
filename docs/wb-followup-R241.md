# WB 交接：R241 / beta93 皮肤 UI 布局修正（并入未构建 beta93）

## 改动
- `skin.bluray 2.0.0~rc170`（并入）：`VideoOSD.xml` 左右时间码底片 148px / 标签 132px（左边距 210 对称、距进度条 12px），消除 `hh:mm:ss` 被截成 `00:00:...` / `02:28:...`；保留更多面板 `itemgap=0` 与 416/462/508/554 自适应边框。
- `DialogFullScreenInfo.xml`、`MusicOSD.xml` 时间标签显式 `(hh:mm:ss)`。
- 文档/门禁：`docs/fix/R241_skin_ui_layout.md`、`scripts/smoke-test-dune` R241 块。

## 需 WB 构建后真机确认
1. 播放任意视频呼出 OSD：左下已播、右下总时长完整显示 `hh:mm:ss`，无省略号；时间底片与进度条不重叠。
2. 焦点移到「更多」：停止/静音/音轨/视频设置/画质/播放信息/书签/设置/TinyPPI 等所有当前可见行全在玻璃底板内；TinyPPI 行背景正常不透明。
3. 按「信息」打开全屏信息页：顶栏已播/总时长/剩余与底部时长均含小时位并到秒；音乐播放 OSD 时间到秒。
4. 回归 Emby 详情页/播放与「更多」原有焦点链不变。
