# WB 交接单：R283 DialogSelect 遥控器下键到不了「取消」（下一版 beta124）

## 交付内容

- 修改：`packages/mediacenter/kodi-theme-bluray/files/1080p/DialogSelect.xml`
  - `list id=3`（简表）与 `list id=6`（详表）各新增三条条件 `ondown`：
    `id8`（条件 `Control.IsVisible(8)`）→ `id7` 取消（`!Control.IsVisible(8) + Control.IsVisible(7)`）
    → `id5` 确定（`!Control.IsVisible(8) + !Control.IsVisible(7) + Control.IsVisible(5)`）。
  - 与原有 `onright` 条件一致，未改动任何 C++、Kodi 补丁、按钮 id 或坐标。
- 门禁：`scripts/smoke-test-dune` 的 R127 断言补强 + 新增 R283 断言。
- 文档：`docs/fix/R283_dialogselect_down_cancel_unreachable.md`。

## 构建要求

- 本修复只涉及 `skin.bluray` 皮肤 XML，**不需要重新编译 `kodi.bin`**，35 个 Kodi 补丁不变。
- 必须重新打包 `kodi-theme-bluray`（输出 `/usr/share/kodi/addons/skin.bluray/1080p/DialogSelect.xml`）
  并生成新的系统镜像；请在发布回执中确认镜像内该 XML 同时包含 `R283` 注释和 6 条 `ondown`。

## 真机验收（beta124）

1. 录屏或 JSON-RPC 复现：`Addon.OpenSettings(pvr.iptvsimple)` → 焦点在「选择对话框」列表，
   连按「下」到末项后再按一次应落到「取消」（不是回绕首项），按 OK 关闭弹窗。
2. 同窗口内按「右」仍可直接到「取消」，左键返回列表，向上键回到列表。
3. 音轨/字幕等使用 `list id=6` 的长列表逐项滚动正常，末项再按下才落到按钮。
4. 抽查另一个使用 `DialogSelect` 的插件配置选择框（如 Emby/脚本插件配置），「下」可达取消。
5. 记录 `kodi.log` 无 `asked to focus, but it can't`、无新 error；验收通过后回填发布回执。
