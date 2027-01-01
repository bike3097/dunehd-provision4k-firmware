# WB 交接单：R284 PVR 列表滚动条焦点死胡同（下一版 beta124，与 R283 同包）

## 交付内容

- 修改以下 5 个皮肤 XML 的 `scrollbar id=60`，新增
  `<onleft>50</onleft><onright>50</onright>`（R284 注释）：
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRChannels.xml`
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRRecordings.xml`
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRSearch.xml`
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRTimers.xml`
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRProviders.xml`
- 根因：频道等 PVR 列表 `id=50` 的 `<onright>60</onright>` 把焦点交到滚动条 60，但滚动条
  无任何方向键导航，焦点困在滚动条（`8/18`），按左/右无反应、回不到列表和底部「返回」。
- 门禁：`scripts/smoke-test-dune` 新增 R284 门禁（5 文件滚动条 60 的 onleft/onright=50 +
  全局「指向滚动条的控件要求滚动条有有效出口」规则）。
- 文档：`docs/fix/R284_pvr_list_scrollbar_focus_trap.md`。

## 构建要求

- 本修复只涉及 `skin.bluray` 皮肤 XML，**不需要重新编译 `kodi.bin`**，35 个 Kodi 补丁不变。
- 请与 R283 一起重新打包 `kodi-theme-bluray` 生成 beta124 系统镜像；在发布回执中确认镜像内
  `MyPVRChannels.xml`（及另外 4 个 PVR XML）含 `R284` 注释和滚动条 `onleft/onright=50`。
- 真机动态验证在 beta123 上通过临时 bind mount 完成并已卸载还原；正式生效需进 beta124。

## 真机验收（beta124）

1. 打开「电视频道」列表（10700），焦点在频道列表；按「右」到滚动条（显示 `n/总数`）后，
   按「左」或「右」应回到频道列表，不再卡在滚动条；滚动条上按「上/下」仍可翻页。
2. 在频道列表连续按「下」到最后一条频道，再按「下」应落到「组: …」按钮，再按「下」落到
   「返回」，按 OK 能正常回到主界面（不得回绕到首条频道或困在滚动条）。
3. 左键进入频道组列表、上下切换分组、右键回频道列表正常。
4. 抽查「录制/搜索/定时/提供商」列表（同改滚动条 60），按右键进滚动条后左右键能回列表。
5. 记录 `kodi.log` 无 `asked to focus, but it can't`、无新 error；验收通过后回填发布回执。
