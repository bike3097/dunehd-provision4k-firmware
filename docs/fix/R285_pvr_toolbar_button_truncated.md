# R285：PVR 底部工具条「视图：切换视图」按钮文字被截断，按文字宽度重排按钮

## 现象（beta123 真机，2027-01-01）

用户反馈电视频道列表底部一排按钮出现文字截断。现场照片中「电视频道」窗口（`MyPVRChannels.xml`，
窗口 10700）底部工具条从左到右为：

```text
组：央视高清 | 筛选 | 视图：切换…（截断成省略号） | 排序：编号 | 升序 | 直播助手
返回
```

「视图：切换…」按钮文字显示不全，其余按钮完整。用户要求调整按钮宽度与文字排布，并动态检查
同类界面。

## 真机运行时标签与字体测量

beta123 上通过 JSON-RPC `GUI.GetProperties(currentcontrol)` 逐个聚焦底部按钮，读取到的实际
label（Kodi 运行时由 C++ 写入动态内容）：

```text
组: 央视高清 / 筛选 / 视图：切换视图 / 排序：编号 / 升序 / 直播助手
```

按钮统一使用皮肤 `Small` 字体（`Font.xml`：`fzltdhk.ttf`，size 23）。用仓库内同一字体
`packages/mediacenter/kodi-theme-bluray/files/fonts/fzltdhk.ttf` 以 23px 实测文字像素宽度：

| 按钮 | 运行时文字 | 文字像素宽 | 修复前宽 | 修复后宽 |
|---|---|---:|---:|---:|
| id=28 频道组 | `组: 央视高清` | 129.5 | 230 | 280 |
| id=31 筛选 | `筛选` | 46 | 200 | 130 |
| id=2 视图 | `视图：切换视图` | 161 | 170 | 230 |
| id=3 排序 | `排序：编号` | 115 | 170 | 190 |
| id=4 升降序 | `升序` | 46 | 150 | 120 |
| id=9901 直播助手 | `直播助手` | 92 | 200 | 170 |

（id=6「显示隐藏频道」radio 宽 250 保持不动，IPTV Simple 场景下由 Kodi C++ 隐藏。）

## 根因

「视图：切换视图」7 个全角字形实测 161px，修复前按钮仅 170px，按钮焦点/描边样式还占用左右
留白，实际可用文字宽度不足 161px，Kodi 按钮文字渲染自动截断并追加省略号。同款 `<include
content="DlgActionButton">` + `Small` 字体 + `w=170` 也出现在指南、录制、定时三个 PVR 窗口的
底部工具条（`$LOCALIZE[457]` 视图按钮），一并统一调整。`MyPVRProviders.xml` 中
`$LOCALIZE[457]` 仅用于 list 的 `viewtype` 属性，不是按钮，无需改动；其余 PVR 对话框没有这个
底部按钮组。

## 修复

按实测文字宽度重排 4 个皮肤 XML 的底部 `grouplist id=20`（只改宽度与注释，不改按钮 id、
label、onclick 与导航关系）：

- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRChannels.xml`
  - id28 频道组 230→280、id31 筛选 200→130、id2 视图 170→230、id3 排序 170→190、
    id4 升降序 150→120、id9901 直播助手 200→170；id6 隐藏频道 radio 250 不变。
  - 含 radio 全部控件总宽 1370 + 6×10 gap = 1430 ≤ grouplist 宽 1470；radio 隐藏时
    1120 + 5×10 = 1170，同样不溢出。
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRGuide.xml`
  - id28 260→280、id3 170→190、id2 170→230（总宽 720 ≤ 1490）。
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRRecordings.xml`
  - id3 170→190、id2 170→230、id4 150→120（总宽 1330 ≤ 1780）。
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRTimers.xml`
  - id3 170→190、id2 170→230（总宽 740 ≤ 1780）。

「视图：切换视图」按钮由 170px 扩到 230px，相比 161px 文字留出 69px 余量，不再出现省略号；
其余按钮按实际文字长度分配宽度，整排仍在原容器内，布局与焦点顺序不变。

## 门禁

- `scripts/smoke-test-dune` 新增 R285 门禁：4 个 PVR XML 必须含 `R285` 注释，解析 `grouplist
  id=20` 后逐项核对上述按钮宽度，并计算「所有子控件宽度 + itemgap」不得超过 grouplist 自身
  `width`，防止以后改宽度把整排撑出容器。
- 同时校验本修复文档与 `docs/wb-followup-R285.md` 存在。

## 真机动态复测结果（beta123，2027-01-01 12:44）

设备为 `1.0.1R1beta123`（BUILD_ID `d21741eaa29634d6d79689dbaf7476f638214d0c`，尚未包含
R283/R284/R285）。测试时将修改后的 `MyPVRChannels.xml`（md5 `61d06abefdfee73302af1c791ffdcf62`，
11583 字节，含 1 处 R285）放到 `/storage/MyPVRChannels-r285.xml`，`mount --bind` 临时覆盖
`/usr/share/kodi/addons/skin.bluray/1080p/MyPVRChannels.xml`，仅执行 `systemctl restart
kodi.service`，未改设置、未重启整机。测后已 `umount` 恢复原文件（md5 回到
`8bc999948818c82583a3c5c7c882fda9`，`grep -c R285` 为 0、无 bind），删除临时 XML 并再次重启
Kodi 回主界面。

JSON-RPC + `Input.ExecuteAction` 实测（`GUI.GetProperties` 读取窗口与当前焦点标签）：

```text
GUI.ActivateWindow(tvchannels) -> 10700 电视频道 | 1 CCTV1 综合
Down x19 -> 10700 | 返回                         # 列表下键仍能到底部「返回」
Up -> 10700 | 组: 央视高清                        # 进入底部工具条
Right -> 10700 | 筛选
Right -> 10700 | 视图：切换视图                   # 「视图」按钮正常可达
Right -> 10700 | 排序：编号
Right -> 10700 | 升序
Right -> 10700 | 直播助手                        # 加宽后仍可到达最后一个按钮
Right -> 10700 | 组: 央视高清                    # 整排回绕正常
Right -> 筛选；Right -> 视图：切换视图；Left -> 筛选
```

复测期间 `kodi.log` 无 `error <general>`、无 `asked to focus, but it can't`、无新警告；
`journalctl -u kodi.service` 重启正常。说明：Kodi 内建 `screenshot` 在本机仍输出全黑（R261
clean overlay 截图路径），无法提供像素级设备截图，截断是否消除以真实字体宽度（161px）与
新按钮宽度（230px）的几何核对为准；beta124 打包后仍建议在真机电视上目视确认四个 PVR 列表的
底部按钮文字完整、无溢出。
