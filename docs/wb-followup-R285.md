# WB 交接单：R285 PVR 底部工具条按钮文字截断（下一版 beta124，与 R283/R284 同包）

## 交付内容

- 调整 4 个皮肤 XML 底部 `grouplist id=20` 按钮宽度（R285 注释），解决「视图：切换视图」在
  170px 按钮内被截断成「视图：切换…」：
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRChannels.xml`：
    频道组 230→280、筛选 200→130、视图 170→230、排序 170→190、升序 150→120、
    直播助手 200→170（整排含隐藏 radio 总宽 1430 ≤ 1470）。
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRGuide.xml`：
    频道组 260→280、排序 170→190、视图 170→230。
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRRecordings.xml`：
    排序 170→190、视图 170→230、升降序 150→120。
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRTimers.xml`：
    排序 170→190、视图 170→230。
- 根因：`Small` 字体 23px 下「视图：切换视图」实测 161px，原按钮仅 170px 宽，加上按钮样式
  留白后可用宽度不足，Kodi 自动省略。新宽度 230px 留出 69px 余量；其余按钮按实际文字宽重新分配。
- 门禁：`scripts/smoke-test-dune` 新增 R285 门禁（4 文件按钮宽度逐项核对 + 工具条总宽不超出
  grouplist 宽度）。
- 文档：`docs/fix/R285_pvr_toolbar_button_truncated.md`。

## 构建要求

- 本修复只涉及 `skin.bluray` 皮肤 XML，**不需要重新编译 `kodi.bin`**，35 个 Kodi 补丁不变。
- 请与 R283、R284 一起重新打包 `kodi-theme-bluray` 生成 beta124 系统镜像；在发布回执中确认镜像内
  上述 4 个 PVR XML 含 `R285` 注释，`MyPVRChannels.xml` 的视图按钮（id=2）宽度为 230。
- 真机动态验证在 beta123 上通过临时 bind mount 完成并已卸载还原；正式生效需进 beta124。

## 真机验收（beta124）

1. 打开「电视频道」列表（10700），按「下」到底部「组: …」工具条，逐项按「右」确认按钮依次为
   「组: … / 筛选 / 视图：切换视图 / 排序：编号 / 升序 / 直播助手」，文字完整显示、不再出现省略号，
   整排不超出面板右边界。
2. 继续按「右」可回绕，按「左」逐项返回；按「下」仍能落到「返回」，按 OK 正常回主界面。
3. 分别打开指南、录制、定时三个 PVR 列表，确认底部同样加宽的「视图：切换视图 / 排序：编号 /
   升降序」文字完整、按钮无重叠或溢出。
4. 记录 `kodi.log` 无 `asked to focus, but it can't`、无新 error；验收通过后回填发布回执。
