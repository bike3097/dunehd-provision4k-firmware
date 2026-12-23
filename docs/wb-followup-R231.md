# WB 交接：beta86（R231 + 尚未构建的 R230/R228/R229）构建与真机验收

> beta85 未构建，直接构建 `1.0.1R1beta86`；本版包含 R231（beta82 影片根页点击无反应、空“已观看 / %”、默认图标缺失）以及 beta85 尚未进入镜像的 R230（截屏花屏/关机 crash）和 R228/R229。

## 必须重新构建的范围

| 包 / 文件 | 变更 | 构建注意 |
|---|---|---|
| Kodi 项目补丁（18 个） | 新增 `kodi-117-r231-video-nav-click-fallback.patch`；修正 `kodi-110-r215-emby-fastvfs-playback.patch` hunk 尾随上下文（仅 patch 上下文，不改行为） | **删除 Kodi 解包/构建目录与 `image/.stamps/kodi` 后干净重编**；按 101.50→102→…→116→117→`kodi-dovi-cmv40-compat.patch` 顺序 `patch -p1 --fuzz=0 --batch`，确认无 `.rej/.orig`。不要把补丁只塞进旧 build 树。 |
| `skin.bluray` | `2.0.0~rc168 → rc169`：`Includes.xml` 观看标签/图标兜底；新增 33 个 `media/Default*.png`；`MyVideoNav.xml` 注释 | 重编皮肤并确认安装树 `addon.xml`、`package.mk` 为 rc169；`media` 下 33 个 `Default*.png` 均存在；旧安装树残留 `default` 文件不会被覆盖为旧版。 |
| `dune-features` | `1.0.5 → 1.0.6`；`dune-selftest.sh v5.7 → v5.8`（20k） | 重编并确认镜像内 `SELFTEST_VER="5.8"`、`PKG_VERSION="1.0.6"`。 |
| beta85 内容（R230 等） | 若构建机曾构建 beta83/84/85，仍需按 R230 交接单清理 Kodi 解包/构建目录后重编；含补丁 114/115/116、R228/R229 的 TinyPPI 0006 / FastVFS 404 / 向导空参等 | 见 `docs/wb-followup-R230.md`、`docs/wb-followup-R229.md`、`docs/wb-followup-R228.md`。 |

## 补丁应用顺序（18 个）

```text
101.50 → 102 → 103 → 104 → 105 → 106 → 107 → 108 → 109 → 110 → 111 → 112 → 113
→ 114 (R230 截图后缓冲) → 115 (R230 关机链路) → 116 (R230 XBPython 退出)
→ 117 (R231 视频导航点击回退) → dovi-cmv40-compat
```

在干净 Kodi `e0614` 基线上按上述顺序执行 `patch -p1 --fuzz=0 --batch`，应全部 0 reject；`tools/emby-r146/compile_check_all.sh` 已更新到 18 个补丁。注意 GNU patch 2.7.6 在 `--fuzz=0` 下要求每个 hunk 至少 3 行尾随上下文，R231 已把补丁 110 的 `VideoPlayer.cpp` hunk 补齐。

## 安装树与构建产物校验

```sh
grep -n 'PKG_VERSION\|version=' \
  /usr/share/kodi/addons/skin.bluray/package.mk /usr/share/kodi/addons/skin.bluray/addon.xml 2>/dev/null
# 期望：2.0.0~rc169
ls /usr/share/kodi/addons/skin.bluray/media/Default*.png | wc -l
# 期望：33
grep -n 'Integer.IsGreater(ListItem.PercentPlayed,0)\|Integer.IsGreater(ListItem.PlayCount,0)' \
  /usr/share/kodi/addons/skin.bluray/1080p/Includes.xml
# 期望：各 1 行；不再有 !String.IsEqual(ListItem.PercentPlayed/PlayCount,0)
strings /usr/lib/kodi/kodi.bin | grep -F \
  'CGUIWindowVideoBase::OnMessage: Action(Info) on navigation item'
# 期望：命中 1 行（补丁 117 已编入；若二进制 stripped，可用构建日志/符号确认）
grep -n 'SELFTEST_VER=' /usr/lib/coreelec/dune-selftest.sh
# 期望：SELFTEST_VER="5.8"
grep -n 'PKG_VERSION=' /usr/share/kodi/addons/script.dune-features/package.mk 2>/dev/null || true
# 期望：1.0.6（若安装树路径为 /usr/share/kodi/addons/script.dune-features）
```

构建回执请附：`smoke-test-dune`、`lint.sh -v`、`verify-kdk --strict`、`audit-extra-scope.sh`、`ci-local.sh` 摘要、镜像产物 SHA256，以及 `compile_check_all.sh` 的 18 补丁编译检查结果（需有真实 Kodi 基线 tar 与含 `compile_commands.json` 的构建目录）。

## 真机验收（全新刷 beta86）

1. **影片根页点击恢复**：进入「影片」根页（列表或海报墙），依次聚焦「文件」「播放列表」「视频插件」按 OK，均应进入对应目录；再进入子文件夹/来源条目按 OK 应继续进入，返回键正常回上级。debug 日志级别下可看到 `CGUIWindowVideoBase::OnMessage: Action(Info) on navigation item ... falling back to default select`（仅导航项出现）。
2. **视频详情页不回归**：电影/剧集条目按 OK 仍进入详情页（窗口 12003），播放按钮按 OK 正常播放；剧集/电影集/插件条目行为与旧版一致。
3. **列表 UI**：根页与普通目录列表显示 `Default*.png` 图标；无空 `%` 与空“已观看”；播放过的影片进度百分比/已看标记仍正常显示。
4. **日志噪声**：`kodi.log` 不再出现 `could not find texture 'Default*.png'`；`grep -c "could not find texture 'Default" /storage/.kodi/temp/kodi.log` 为 0。
5. **自检 v5.8**：`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle`，期望 `FAIL=0`；`20k` 的 `R231 默认图标 / 观看标签 / 点击回退补丁 / 皮肤贴图日志` 四项均 PASS。
6. **同步验收 beta85/R230**：播放中/暂停/主界面各截屏 1 张无彩条/噪点；设置→电源关机与重启各一次成功、无新 `kodi_crashlog`、无 `_ctypes.so` 栈；普通 `systemctl stop kodi` 可正常退出。
7. 回传 `dune-logs-v5.8-*.tar.gz`、截屏图片，并注明是否全新刷机/旧 profile 升级。

## 已知说明与边界

- 补丁 117 将视频窗口的 `Action(Info)` 对“父目录/分享源/添加源/非 strm 播放列表/`library://` 虚拟根/普通文件夹/插件文件夹”回退为默认 `OnSelect`；数据库对象、插件条目、视频版本仍由 `OnItemInfo` 展示详情。该判断依赖 `CFileItem` 标志，若真机发现某类特殊条目点击行为不符，请连同 debug 日志（含回退标记）回传。
- 33 个 `Default*.png` 为自绘白色透明图标，无外部素材；`verify-skin-clean.py` 通过 `KODI_DEFAULT_ICONS` 将这批运行时按名加载资产纳入白名单。
- 当前仅完成源码与零 fuzz 补丁应用校验，**未在 WB 构建镜像，未真机验证**；本交接单中的真机验收项需实际执行后再勾选。
