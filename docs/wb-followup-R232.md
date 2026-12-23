# WB 交接：beta87（R232 + 尚未构建的 R231/R230/R228/R229）构建与真机验收

> beta83–beta86 均未构建，直接构建 `1.0.1R1beta87`；本版包含 R232（libinput 重复键 debug、默认 sources.xml 空标签、自检 v5.9 20l、R230 文档计数修正），以及尚未进入镜像的 R231（影片根页点击回退/空观看标签/33 个默认图标）、R230（截屏花屏/关机 crash）和 R228/R229。

## 必须重新构建的范围

| 包 / 文件 | 变更 | 构建注意 |
|---|---|---|
| Kodi 项目补丁（19 个） | 新增 `kodi-118-r232-libinput-repeat-noise.patch`；含尚未构建的 114/115/116/117 | **删除 Kodi 解包/构建目录与 `image/.stamps/kodi` 后干净重编**；按 101.50→102→…→117→118→`kodi-dovi-cmv40-compat.patch` 顺序 `patch -p1 --fuzz=0 --batch`，确认无 `.rej/.orig`。不要把补丁只塞进旧 build 树。 |
| Kodi 默认配置 | `packages/mediacenter/kodi/config/sources.xml` 增加空的 `<programs>/<files>/<games>` 节点 | 确认安装树 `/usr/share/kodi/config/sources.xml` 含三节；项目级无覆盖文件；清理旧 `image` 中 Kodi 配置包或重编 Kodi 配置安装步骤。 |
| `dune-features` | `1.0.6 → 1.0.7`；`dune-selftest.sh v5.8 → v5.9`（20l） | 重编并确认镜像内 `SELFTEST_VER="5.9"`、`PKG_VERSION="1.0.7"`。 |
| `skin.bluray` | 保持 `2.0.0~rc169`（R231 的 33 个 `media/Default*.png`、观看标签/图标兜底） | 若构建机曾产出 rc168 旧安装树，需清旧皮肤包/安装树后重编，确认 33 个 `Default*.png` 存在。 |
| 历史内容（R230/R228/R229） | 补丁 114/115/116、TinyPPI 0006 默认 8099、FastVFS 404、向导空参、evrepeat/udev 等 | 见 `docs/wb-followup-R230.md`、`docs/wb-followup-R229.md`、`docs/wb-followup-R228.md`。 |

## 补丁应用顺序（19 个）

```text
101.50 → 102 → 103 → 104 → 105 → 106 → 107 → 108 → 109 → 110 → 111 → 112 → 113
→ 114 (R230 截图后缓冲) → 115 (R230 关机链路) → 116 (R230 XBPython 退出)
→ 117 (R231 视频导航点击回退) → 118 (R232 libinput 重复键降噪) → dovi-cmv40-compat
```

在干净 Kodi `e0614` 基线上按上述顺序执行 `patch -p1 --fuzz=0 --batch`，应 19/19 全部 0 reject；`tools/emby-r146/compile_check_all.sh` 已更新到 19 个补丁（含补丁 118 的 `LibInputKeyboard.cpp` 编译检查）。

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
grep -n '<programs>\|<files>\|<games>' /usr/share/kodi/config/sources.xml
# 期望：三节各 1 行，节内仅 <default pathversion="1"></default>
grep -n 'SELFTEST_VER=' /usr/lib/coreelec/dune-selftest.sh
# 期望：SELFTEST_VER="5.9"
grep -n 'PKG_VERSION=' /usr/share/kodi/addons/script.dune-features/package.mk 2>/dev/null || true
# 期望：1.0.7（若安装树路径为 /usr/share/kodi/addons/script.dune-features）
```

补丁 118 未新增可 grep 的日志字面量，删除的是既有 debug 输出；构建期以补丁应用/编译检查为准，真机以 `kodi.log` 不再出现 `could not get key repeat ... (Function not implemented)` 为验收证据。

构建回执请附：`smoke-test-dune`、`lint.sh -v`、`verify-kdk --strict`、`audit-extra-scope.sh`、`ci-local.sh` 摘要、镜像产物 SHA256，以及 `compile_check_all.sh` 的 19 补丁编译检查结果（需有真实 Kodi 基线 tar 与含 `compile_commands.json` 的构建目录）。

## 真机验收（全新刷 beta87）

1. **R232 日志降噪**：`grep -c 'could not get key repeat' /storage/.kodi/temp/kodi.log` 期望 0；`grep -c 'tag is missing or sources.xml is malformed'` 期望 0；`grep -c 'JSONRPC: Value does not match any of the enum values\|JSONRPC: Array element at index'` 期望 0；`grep -c 'rpc Player.GetItem failed'` 期望 0。
2. **自检 v5.9**：`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle`，期望 `FAIL=0`；20l 的 `R232 JSONRPC枚举日志 / R232 libinput重复键日志 / R232 默认媒体源标签` 均 PASS；20k 的 R231 四项与 20j 的 R228/R229 项均 PASS。
3. **R231 点击/UI**：进入「影片」根页（列表或海报墙），依次聚焦「文件」「播放列表」「视频插件」按 OK 均应进入对应目录；电影/剧集条目按 OK 仍进详情页（12003）；列表显示 `Default*.png` 图标，无空 `%`/空“已观看”；`kodi.log` 无 `could not find texture 'Default*.png'`。
4. **R230 截屏/关机**：播放中/暂停/主界面各截屏 1 张无彩条/噪点；设置→电源关机与重启各一次成功、无新 `kodi_crashlog`、无 `_ctypes.so` 栈；普通 `systemctl stop kodi` 可正常退出。
5. **R228/R229 回归**：TinyPPI 8099 默认监听、设置向导无空参 `InstallAddon`、FastVFS 字幕扫描无 404 父目录枚举、`evrepeat` 无报错。
6. 回传 `dune-logs-v5.9-*.tar.gz`、截屏图片，并注明是否全新刷机/旧 profile 升级。

## 已知说明与边界

- 旧 profile 的 `/storage/.kodi/userdata/sources.xml` 若缺 `programs/files/games` 三节，首次退出 Kodi 通常会自动回写补齐；自检 v5.9 对该用户文件缺标签只记 `info`，不判 FAIL。全新刷机应直接复制新默认文件。
- `JSONRPC Server: Failed to bind IPv4 serversocket`、xkb unsupported、DBus UPower/ConsoleKit/UDisks、ALSA surround40/51/ELD、CBluray AACS/JAVA_HOME 等保留为平台/环境探测日志，不在 R232 修改范围。
- 当前仅完成源码与零 fuzz 补丁应用校验，**未在 WB 构建镜像，未真机验证**；本交接单中的真机验收项需实际执行后再勾选。
