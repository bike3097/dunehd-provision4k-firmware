# R126 kodi.log 审计与修复

输入：用户上传的 2026-12-16 21:31 启动日志（并补查了盒子当前 `kodi.log` 与本机 Emby 服务端日志）。
设备：192.168.1.13，固件 1.0.1R1beta54，Kodi 21.3，内核 4.9.269。

## 结论摘要

| 日志现象 | 判定 | 处理 |
|---|---|---|
| `Fontset with name 'Arial Unicode MS' was not found` | 旧皮肤/旧 guisettings 存量字体名，旧 set 仍为 Arial Unicode MS；本皮肤没有该 fontset，Kodi 每次启动回退 Default | 已修：Font.xml 增加同字库 `Arial Unicode MS` 别名（idloc 31644）并补双语字符串；皮肤 rc132 |
| Emby 401 `Invalid user or password entered`（21:33:42 / 21:36:34） | 两次登录实际打在 `192.168.1.9:19798` 的 CloudDrive 内置 Emby 服务（id `5292b90c...`），不是 8096 的真实 Emby（id `8dd8cbde...`）；CloudDrive 拒绝该账号 | 非固件缺陷；登录时需选 `http://192.168.1.9:8096` 或手动输入 8096 地址，不要选 19798 |
| `EMBY.emby.emby: Username cannot be empty`（21:39:20） | 21:36:52 已切到真实 Emby 8096，但提交登录时用户名为空，插件在发请求前本地拒绝；真实 Emby 服务端没有收到来自 192.168.1.13 的认证请求 | 重新输入用户名/密码；盒子端无法替用户填凭据 |
| `DBus error ... UPower was not provided` | CoreELEC 无笔记本电池服务，Kodi 启动固定探测噪声 | 无需处理 |
| `JSONRPC: Could not parse type "Setting.Details.SettingList"` | Kodi 21.3 启动时类型前向引用，随后自动 Resolve | 无需处理 |
| `Control 1300 in window 13000 has been asked to focus, but it can't` | 21:40 用户进入 CoreELEC Settings 的 connman/bluetooth 配置窗时产生，属于 service.coreelec.settings 的窗口焦点，不是 skin.bluray | 与本皮肤无关，记录备查 |
| 安装版本：`skin.bluray 2.0.0~rc129`、`script.dune-control 1.0.2`，无 `zz-bluray-playback.xml` | 该日志来自 19:27 编译的旧固件（早于 R124 21:23 / R125 21:36 提交），未包含最新播放页与自检脚本改动 | 需用 WorkBuddy 拉取最新 `466...` 后增量编译再验证 |

## 本机 Emby 侧佐证

- 本机 `EmbyServer.exe` 监听 8096，服务端日志 21:36:19 有一次从 Emby Web 修改密码成功（HTTP 204）；21:36:52 之后盒子未向 8096 发起登录请求。
- 本机 19798 端口监听进程为 `clouddrive.exe`，Kodi 发现的 19798 服务器即 CloudDrive 的 Emby 兼容服务；Kodi 前两次 401 均指向它。
- 21:39:43 本机 `127.0.0.1` 的 `POST /Users/AuthenticateByName` 失败（Password not correct）不是盒子请求；真实 Emby 的 admin 密码需以本机 Emby 服务端当前设置为准。

## 代码改动

- `packages/mediacenter/kodi-theme-bluray/files/1080p/Font.xml`：新增 `<fontset id="Arial Unicode MS" idloc="31644" unicode="true">`，字体条目与 Default 完全一致（fzltdhk.ttf + TinyPPI 兼容条目），不再触发启动警告。
- 皮肤语言包新增 `#31644`（中英）。
- 版本：`skin.bluray 2.0.0~rc132`；冒烟新增 29e-1 回归判据。
- 验证：`lint.sh` FAIL=0、kdk errors=0 warnings=0、skin_audit 全部通过、`smoke-test-dune` PASS=224 FAIL=0 SKIP=104。
