# 8080 远程控制通道说明（遥控器 app 接入指南）

> 生成日期：2026-12-07
> 适用固件：`DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261207130359-Generic.img.gz` 及后续版本
> 用途：后期开发"类似遥控器的手机/网页 app"通过此通道控制蓝光机

## 1. 通道概述

本固件在 Kodi（Kodi 21 / Omega）内启用了 **webserver**，通过 HTTP 提供 **JSON-RPC** 接口，
这是遥控器 app 控制蓝光机的**唯一编程接口**。可控制：播放/暂停/快进、音量、导航、切换音轨字幕、
读取播放状态、发送按键（含遥控器按键模拟）、电源管理等。

| 项 | 值 |
|----|----|
| 协议 | HTTP（明文） |
| 端口 | `8080`（`services.webserverport`） |
| 监听地址 | `0.0.0.0`（所有网卡，含 WiFi/有线） |
| 认证 | 关闭（`services.webserverauthentication=false`），免密直连 |
| 接口路径 | `http://<蓝光机IP>:8080/jsonrpc` |
| 静态网页界面 | 已裁剪（`webinterface.default` 移除），浏览器访问根路径可能 404 —— 不影响 `/jsonrpc` |
| webserver 库 | `libmicrohttpd` 1.0.1（静态链接进 `kodi.bin`） |

> **安全提示**：免密仅适合隔离的家庭局域网。若设备暴露在公网，请在路由器上禁止 8080 端口映射。
> 后期若要加密码，把 `services.webserverauthentication` 改为 `true` 并设置 username/password，
> 同步修改 `webserver-selfheal.py` 的 `DESIRED` 字典即可（自愈会强制覆盖用户配置）。

## 2. 快速验证（拿到机器后第一步）

```bash
# 替换 <设备IP> 为蓝光机实际 IP
curl -s -X POST http://<设备IP>:8080/jsonrpc \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","method":"JSONRPC.Ping","id":1}'
# 期望: {"id":1,"jsonrpc":"2.0","result":"pong"}
```

## 3. 常用 JSON-RPC 方法（遥控器 app 核心）

### 3.1 播放控制
```jsonc
// 播放/暂停切换
{"jsonrpc":"2.0","method":"Player.PlayPause","params":{"playerid":1},"id":1}
// 停止
{"jsonrpc":"2.0","method":"Player.Stop","params":{"playerid":1},"id":1}
// 快进（方向: forward/backward）
{"jsonrpc":"2.0","method":"Player.Seek","params":{"playerid":1,"value":"smallforward"},"id":1}
// 获取播放状态（含当前文件、时间、音量）
{"jsonrpc":"2.0","method":"Player.GetProperties","params":{"playerid":1,"properties":["time","totaltime","speed","volume"]},"id":1}
```

### 3.2 音量
```jsonc
// 音量 +（相对）
{"jsonrpc":"2.0","method":"Application.SetVolume","params":{"volume":"increment"},"id":1}
// 静音切换
{"jsonrpc":"2.0","method":"Application.SetMute","params":{"mute":"toggle"},"id":1}
```

### 3.3 模拟遥控器按键（最像"遥控器"的做法）
```jsonc
// 发送单个按键（如 OK / UP / DOWN / BACK / PLAY）
{"jsonrpc":"2.0","method":"Input.ExecuteAction","params":{"action":"up"},"id":1}
// 或直接发按键名
{"jsonrpc":"2.0","method":"Input.KeyPress","params":{"key":" Return"},"id":1}
```
常用 action：`up`/`down`/`left`/`right`/`select`/`back`/`home`/`play`/`pause`/`stop`/
`nextitem`/`previousitem`/`volumeup`/`volumedown`/`mute`/`osd`/`info`/`contextmenu`。

### 3.4 导航 / 打开界面
```jsonc
// 回到主页
{"jsonrpc":"2.0","method":"GUI.ActivateWindow","params":{"window":"home"},"id":1}
// 显示通知（验证通道最直观）
{"jsonrpc":"2.0","method":"GUI.ShowNotification","params":{"title":"遥控器","message":"已连接","displaytime":2000},"id":1}
```

### 3.5 系统 / 电源
```jsonc
// 关机
{"jsonrpc":"2.0","method":"System.Shutdown","id":1}
// 重启
{"jsonrpc":"2.0","method":"System.Reboot","id":1}
// 获取系统信息
{"jsonrpc":"2.0","method":"System.GetInfoLabels","params":{"labels":["System.DeviceName","System.Version"]},"id":1}
```

## 4. 获取 playerid

蓝光播放时 playerid 通常为 `1`（视频）。稳妥做法是先查询：

```bash
curl -s -X POST http://<设备IP>:8080/jsonrpc \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","method":"Player.GetActivePlayers","id":1}'
# 返回 [{"playerid":1,"type":"video"}] 即为视频播放器
```

## 5. 首次开机向导兼容性

本固件开机时会运行两个自愈服务（在 Kodi 启动前）：
- `skin-selfheal.sh`：修正残留的失效皮肤 ID
- `webserver-selfheal.py`：强制把 `/storage/.kodi/userdata/guisettings.xml` 的 webserver 设为
  `port=8080 / authentication=false / webskin=""`

因此即使老用户 `/storage` 里残留旧配置（webserver=false 或完全没有 services 段），
重启后也会自动修正为免密 8080，**无需手动清配置**。自愈会生成 `.bak` 备份，可回查。

## 6. 相关源码位置

| 文件 | 作用 |
|------|------|
| `projects/Amlogic-ce/devices/Amlogic-ng/options` | `KODI_WEBSERVER_SUPPORT="yes"` 开关 |
| `projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml` | 镜像默认 services 配置（模板） |
| `.../filesystem/usr/lib/libreelec/webserver-selfheal.py` | 老用户配置自愈（强制 8080 免密） |
| `.../filesystem/usr/lib/libreelec/skin-selfheal.sh` | 调用上面的自愈脚本 |
| `projects/Amlogic-ce/packages/mediacenter/kodi/package.mk` | libmicrohttpd 依赖 + addon 裁剪 |
| `/usr/lib/kodi/kodi.bin`（镜像内） | 静态链接 libmicrohttpd，含 `/jsonrpc` handler |

## 7. 未验证项（需在目标机实测）

- 8080 端口实际监听与局域网可达性（沙箱无法运行 ARM 镜像）
- 免密 JSON-RPC 调用端到端成功（`JSONRPC.Ping` → `pong`）
- 遥控器按键 action 在蓝光播放态的实际响应

以上为**编译期证据**（kodi.bin 含 `MHD_start_daemon`/`/jsonrpc` 符号 + guisettings 配置正确），
实机验证按上文 §2 的 curl 命令执行即可。
