# R229：TinyPPI 8099 Web 仪表板默认关闭修复（beta84）

## 现象与日志证据

- beta82 全新刷机后，TinyPPI 服务正常启动（`kodi.log`：`TinyPPI: KodiMonitor started`，01:26:40），但**全篇没有任何** `script.tinyppi --> web: dashboard listening on ...` 或 `cannot bind port 8099` 日志，说明 `WebDashboard.apply_settings()` 在 `web_enabled != true` 分支直接 `stop()` 返回，8099 从未监听。
- 18:47:50 打开 `DialogAddonSettings.xml` 后 13 秒关闭，仍没有 web 启动日志；说明仪表板设置未保存为开（Kodi 插件设置页只有按 OK 才 `SaveSettings`，按返回会丢弃改动），或该次打开的不是 TinyPPI 配置页。
- 结论：**不是 Kodi 21.3 不支持 8099**。TinyPPI v2.7.6 的 Web 仪表板是纯 Python `ThreadingHTTPServer`，依赖的只有 `xbmc`/`xbmcaddon`/`xbmcgui`/`xbmcvfs` 在 Kodi 21.3 已有的接口；真正原因是上游 `settings.xml` 的 `web_enabled` 默认 `false`，全新刷机清空 `addon_data` 后恢复默认关闭，与 beta75 旧 profile 里已手动开启的状态不同。
- 另核对上游 `resources/lib/ui/overlay.py` 有 `major_version < 22` 的浮层版本门槛（补丁 0001 已降到 21），该门槛只限制浮层入口，不限制后台 Web 服务；`web/server.py` 与 `snapshot.py` 没有 Kodi 22 专属 API 调用。

## 源码修复

新增 `projects/Amlogic-ce/packages/mediacenter/kodi-addon-tinyppi/patches/0006-dune-enable-web-dashboard-by-default.patch`：

1. `resources/settings.xml`：`Dashboard` 分类的 `web_enabled` 默认值 `false → true`（端口默认仍为 8099）。
2. `resources/lib/service/monitor.py`：
   - 引入 `xbmcvfs`；
   - 新增 `_ensure_dashboard_default(addon)` 一次性迁移：检查 `special://profile/addon_data/script.tinyppi/.dune_web_default_v1`，不存在时若 `web_enabled != true` 则写为 `true` 并输出 INFO 日志 `TinyPPI --> dashboard enabled by Dune default`，然后写标记文件；
   - 在 `monitor.apply_dashboard_settings()` 之前调用，确保 beta82 旧 profile 升级后首次启动也能打开 8099；标记写入后用户主动关闭仪表板不会被每次开机强行覆盖。
3. 未修改上游 `web/server.py` 与 `snapshot.py`；默认保持 `web_auth_read=false`（读接口免令牌，DuneRemote 旧配置也可直接读取；控制接口仍必须令牌），如需局域网读鉴权可在 Dashboard 设置中打开。

## 验证

- 真实上游 TinyPPI `fc325e7ce339f64c68e70cfd13cf0303aeae6c39` 源码上 `0001–0006` 全部 `patch -p1 --fuzz=0` 应用成功，`monitor.py` `py_compile` 通过。
- 主机 Python 3.11 + Kodi API mock 实测：
  - 首次启动（profile 无标记、`web_enabled=false`）：迁移写 `true` 与标记；`WebDashboard.apply_settings()` 启动监听；`GET /api/hello` 返回 `200`，`name=TinyPPI`、`version=2.7.6`、`auth_read=false`；`GET /` 返回 200（5004 字节，含 TinyPPI 页面）；停止后 `running=False`。
  - 二次启动（标记已存在、用户设置 `false`）：不覆盖，服务不启动。
- 日志预期：全新刷机/升级后 `kodi.log` 应出现 `script.tinyppi --> web: dashboard listening on http://<设备IP>:8099/`；如端口被占用则出现 `script.tinyppi --> web: cannot bind port 8099`（ERROR）。
- `dune-selftest v5.6` 新增 `20j-6` 静态与日志核验；`scripts/smoke-test-dune` 增加正/负 mock 门禁。
- 版本：`1.0.1R1beta84`；`dune-features 1.0.4`；`dune-selftest v5.6`；皮肤仍 `2.0.0~rc168`。

## 真机复测

全新刷 beta84（或升级后首次启动）后：

1. `sh /usr/lib/coreelec/dune-selftest.sh --no-bundle`：`R229 TinyPPI 8099默认值/迁移/监听` 均应 PASS。
2. `grep -n "TinyPPI" /storage/.kodi/temp/kodi.log` 应看到 `dashboard listening on http://192.168.1.13:8099/`。
3. 浏览器打开 `http://192.168.1.13:8099/` 应显示 TinyPPI 仪表板；DuneRemote 中 TinyPPI 测试连接应显示版本 `2.7.6`。
4. TinyPPI 设置 → Dashboard：网页仪表板应为开，底部说明文字完整（R228 布局）；关闭并重启后 8099 不再监听，重新打开并重启后恢复。
