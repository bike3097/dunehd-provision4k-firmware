# WB 交接：beta85（R230 + R228/R229）构建与真机验收

> beta84 未构建，直接构建 `1.0.1R1beta85`；本版包含 R230（beta82 真机截屏花屏、关机无法关机、selftest 误报修复）以及尚未进入镜像的 R228/R229（beta84 内容）。

## 必须重新构建的范围

| 包 / 文件 | 变更 | 构建注意 |
|---|---|---|
| Kodi 项目补丁（`projects/Amlogic-ce/packages/mediacenter/kodi/patches/`） | 新增 `kodi-114-r230-screenshot-aml-backbuffer.patch`、`kodi-115-r230-powerdown-shutdown.patch`、`kodi-116-r230-xbpythonshutdown.patch` | **清理 Kodi 解包/构建目录与 stamp 后干净重编**（不要把补丁只塞进旧 build 树）；确认补丁按字母序应用到 116 后再应用 `kodi-dovi-cmv40-compat.patch`。 |
| `dune-features` | `1.0.4 → 1.0.5`；`dune-selftest.sh` v5.6 → **v5.7**（验收4 decoder timeout 误报修复） | 重编并确认镜像内 `SELFTEST_VER="5.7"`、`PKG_VERSION="1.0.5"`。 |
| `kodi-addon-tinyppi`（beta84 内容） | R229 的 `0006-dune-enable-web-dashboard-by-default.patch`（默认开启 8099 + `.dune_web_default_v1` 一次性迁移） | 若构建机曾构建过 beta83，仍需删除旧解包/构建目录与 stamp 后重编，确认安装树 settings 默认 `web_enabled=true`、monitor.py 含迁移函数。 |
| `skin.bluray` / 其他 R228 项 | 与 beta84 交接一致（rc168、DialogAddonInfo/DialogAddonSettings 布局、FilteredMovies 等） | 按 R228/R229 交接单继续生效。 |

## 补丁应用顺序（17 个）

```text
101.50 → 102 → 103 → 104 → 105 → 106 → 107 → 108 → 109 → 110 → 111 → 112 → 113
→ 114 (R230 截图后缓冲) → 115 (R230 关机链路) → 116 (R230 XBPython 退出) → dovi-cmv40-compat
```

在干净 Kodi `e0614` 基线上按上述顺序执行 `patch -p1 --fuzz=0 --batch`，应全部 0 reject；`tools/emby-r146/compile_check_all.sh` 已改为应用并编译检查全部 17 个补丁。

## 安装树与构建产物校验

```sh
grep -n 'SELFTEST_VER=' /usr/lib/coreelec/dune-selftest.sh
# 期望：SELFTEST_VER="5.7"
grep -n 'OpenDecoder decoder timeout' /usr/lib/coreelec/dune-selftest.sh
# 期望：仅出现在注释中，用于说明排除该正常配置行；统计正则只含 decoder timeout - elf:
grep -n 'kodi-114-r230\|kodi-115-r230\|kodi-116-r230' /path/to/kodi-build.stamp 2>/dev/null
# 或核对 WB 构建日志中三个补丁均 applied
```

构建回执请附：`smoke-test-dune`、`lint.sh -v`、`verify-kdk --strict`、`audit-extra-scope.sh`、`ci-local.sh` 摘要、镜像产物 SHA256，以及 `compile_check_all.sh` 的 17 补丁编译检查结果（需有真实 Kodi 基线 tar 与含 compile_commands.json 的构建目录）。

## 真机验收（全新刷 beta85）

1. **截屏不花屏**：播放 HDR/SDR 影片时（有字幕画面）截屏 1 张；暂停后再截屏 1 张；回到主界面再截屏 1 张。三张均应正常：主界面完整；播放/暂停截屏背景为干净视频画面（或视频层不可用时干净黑底）+ 正确字幕，无左侧彩条、灰白噪点、横向重复字幕纹理。`kodi.log` 如为 debug 级别可看到 `CScreenshotSurfaceAML::Capture - captured 1920x1080`，且无 `glReadPixels failed`。
2. **关机/重启恢复正常**：设置 → 电源 → 关机，系统应完成断电（而不是 2 秒后又被拉起回到 Kodi）；再开机后检查 `/storage/.kodi/temp/kodi_crashlog*` 不应有本次时间的新 crashlog，`kodi.log` 不应出现 `Application stopped` 后紧接 `_ctypes.so` 崩溃栈。设置 → 电源 → 重启同样应一次成功。
3. **普通退出不回归**：若通过 `systemctl stop kodi` 或信号触发退出，Kodi 应正常结束，不再出现“TMSG_QUIT 不退出”的问题（补丁 115 保留 TMSG_QUIT 的 Stop()）。
4. **自检 v5.7**：`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle`，期望 `FAIL=0`；日志中 `CAMLCodec::OpenDecoder decoder timeout: 5s` 存在时 `验收4 播放稳定性` 仍应为 PASS；若出现真实 `decoder timeout - elf:[...ms]` 则应 FAIL。
5. **回归 beta84 项**：TinyPPI 8099 开箱监听；R228 列出的插件界面/向导/日志项与 R229 自检项均 PASS。
6. 回传日志包（`dune-logs-v5.7-*.tar.gz`）与截屏图片，并确认 `kodi.log`、`kodi.old.log` 时间戳对应本次启动。

## 已知说明

- 补丁 116 选择在退出阶段跳过 `PyDict_Clear/Py_Finalize`，让进程结束回收主解释器，以避免插件 ctypes 回调在 finalize 过程中重入崩溃；各插件子解释器仍由 CPythonInvoker 正常结束。该取舍会在进程退出瞬间保留少量主解释器内存，随进程退出释放。
- JSONRPC `Failed to bind IPv4 serversocket` 后立即 `Successfully initialized` 为启动时 IPv6 双栈与 IPv4 绑定顺序造成的 debug 噪声，不阻塞 JSONRPC 功能，本版未修改。
