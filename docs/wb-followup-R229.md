# WB 交接：beta84（R228 + R229）构建与真机验收

> beta83 未构建，直接被 beta84 取代；本版包含 R228（beta82 v5.4 日志与界面修复）和 R229（TinyPPI 8099 默认启用）。目标版本 `1.0.1R1beta84`。

## 必须重新构建的范围

| 包 / 文件 | 变更 | 构建注意 |
|---|---|---|
| `kodi-addon-tinyppi`（`fc325e7` + `0001–0006`） | 新增 `0006-dune-enable-web-dashboard-by-default.patch`（settings 默认 `web_enabled=true`；monitor 一次性迁移） | **删除旧 `kodi-addon-tinyppi` 解包/构建目录与 stamp 后重编**，确认安装树 `resources/settings.xml` 的 `web_enabled` 默认 `true`、`monitor.py` 含 `.dune_web_default_v1` |
| `dune-features` | `1.0.3 → 1.0.4`；`dune-selftest.sh` v5.5 → **v5.6**（20j-6） | 重编并确认镜像内 `SELFTEST_VER="5.6"` |
| `skin.bluray` | `rc168`（R228 已验证，未再变更） | 确认 `addon.xml` / `package.mk` 为 `2.0.0~rc168` |
| Kodi / CoreELEC-settings / evrepeat | R228 已改，beta83 未构建，本次一并进入 beta84 | 按 R228 交接单干净重编相关包 |

## 安装树校验

```sh
grep -n 'id="web_enabled"' -A4 /usr/share/kodi/addons/script.tinyppi/resources/settings.xml
# 期望：<default>true</default>
grep -n '_ensure_dashboard_default\|dune_web_default_v1' \
  /usr/share/kodi/addons/script.tinyppi/resources/lib/service/monitor.py
grep -n 'SELFTEST_VER=' /usr/lib/coreelec/dune-selftest.sh
# 期望：SELFTEST_VER="5.6"
grep -n 'R229 TinyPPI 8099' /usr/lib/coreelec/dune-selftest.sh
```

## 真机验收（全新刷机，仅 Emby 即可）

1. 首次进桌面后看 `kodi.log`：`TinyPPI: KodiMonitor started` 之后应有 `script.tinyppi --> web: dashboard listening on http://<设备IP>:8099/`；无 `cannot bind port 8099`、无 `dashboard default migration failed`。
2. 浏览器 `http://<设备IP>:8099/`：页面正常加载；`http://<设备IP>:8099/api/hello` 返回 `TinyPPI`、版本 `2.7.6`、`auth_read=false`。
3. TV：设置 → 插件 → 程序插件 → TinyPPI → 配置 → 网页仪表板：默认开，底部说明文字完整（R228 布局）；关闭并按 OK 后 8099 停止，重启后保持关闭；重开并 OK 后恢复。
4. DuneRemote → 设置 → TinyPPI 监控数据源：端口 8099、令牌可留空（读鉴权默认关），测试连接成功并显示 2.7.6；监控页不再回退 InfoLabels。
5. 运行 `sh /usr/lib/coreelec/dune-selftest.sh --no-bundle`（v5.6）：期望 FAIL=0；`R228 *` 与 `R229 TinyPPI 8099*` 均为 PASS（无迁移标记且 web_enabled=false 才会 FAIL）。
6. 回传日志包（`dune-logs-v5.6-*.tar.gz`）与构建回执（smoke/lint/kdk/audit-extra/ci-local 摘要、产物 SHA256）。

## 升级旧 profile 说明

已有 beta82 profile 若 `addon_data/script.tinyppi/settings.xml` 里 `web_enabled=false`，首次启动 beta84 时 `monitor.py` 会写入 `true` 并生成 `.dune_web_default_v1` 标记后立刻启动 8099，无需手动清数据；若用户此后在设置中主动关闭，标记会阻止再次强制打开。
