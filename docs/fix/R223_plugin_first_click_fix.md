# R223 修复：首次点击「插件管理」退回主页（皮肤 rc167）

目标版本：`1.0.1R1beta82`（随 beta82 一并进入 WB 构建）  
问题范围：设置 → 系统 → 插件管理（`ActivateWindow(AddonBrowser)`）

## 一、现象与根因

现象：新刷机、清空皮肤设置或恢复备份后，第一次点击「插件管理」会先闪一下插件浏览器然后直接回到主页；Kodi 进程未崩溃，第二次点击即可正常进入插件列表。

根因在皮肤 `packages/mediacenter/kodi-theme-bluray/files/1080p/AddonBrowser.xml`：

```xml
<onload condition="!Skin.HasSetting(bluray.routed.home)">ActivateWindow(Home)</onload>
<onload condition="!Skin.HasSetting(bluray.routed.home)">Skin.SetBool(bluray.routed.home)</onload>
```

这两条是 rc16 为“切换皮肤后恢复窗口为空导致黑屏”加入的一次性迁移逻辑，依赖 Skin 设置 `bluray.routed.home` 标记去重：

1. 新刷机/皮肤设置重置/恢复旧备份后 `bluray.routed.home` 为空；
2. 首次点击「插件管理」→ `ActivateWindow(AddonBrowser)` 打开窗口 10040；
3. 窗口 `onload` 命中 `!Skin.HasSetting(bluray.routed.home)`，立即执行 `ActivateWindow(Home)` 跳回主页，并写入标记；
4. 第二次点击时标记已存在，两条 `onload` 都不执行，于是正常进入插件界面。

所以表现为“第一次退回主页、第二次正常”，且日志没有崩溃栈；这与用户反馈完全一致。

## 二、修复

- 删除 `AddonBrowser.xml` 中两条 `bluray.routed.home` `onload` 与对应旧注释，窗口不再主动跳主界面；空列表时保留既有空态提示和底部「返回主页」按钮。
- 皮肤版本 `2.0.0~rc166` → `2.0.0~rc167`（`files/addon.xml`、`package.mk`、`changelog.txt`）。
- 更新 beta82 发布说明、README 与冒烟门禁 `R223`：断言 `AddonBrowser.xml` 不含 `ActivateWindow(Home)`、`bluray.routed.home`、`<onload>`，且皮肤版本与 changelog 已更新。
- 当前启动链已由 `kodi-config` / `skin-selfheal.sh` 在 Kodi 启动前强制校正皮肤为 `skin.bluray`，不再需要 AddonBrowser 窗口级首次跳转兜底；删除该逻辑不影响旧皮肤清理与空态展示。

## 三、验证

- `smoke-test-dune`：`R223 plugin first-click assertions OK`，结果 `PASS=329 FAIL=0 SKIP=113`（113 条为未构建镜像产物时的既有 SKIP）。
- `scripts/lint.sh -v`：`FAIL=0 SKIP=1`（aarch64 交叉 ASan 工具链未安装，属既有 SKIP）。
- `scripts/verify-kdk --strict`：`errors=0 warnings=0`，PASS。为满足 `addon.xml` `<news>` 1500 字符上限，将最旧 rc154 单行移出 news（完整历史仍在 `changelog.txt`），当前 news 长度 1466。
- 真机验收（待 WB 构建 beta82）：删除/清空皮肤设置标记或全新刷机后，第一次进入 设置 → 系统 → 插件管理 即直接打开插件浏览器且停留；不再出现先回主页再点第二次的行为。当前环境没有真机，未做实际遥控器点击验收。
