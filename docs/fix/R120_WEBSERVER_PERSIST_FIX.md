# R120 8080 Web 服务开启状态跨重启保持修复

## 问题现象

用户在 Kodi「设置 → 服务 → Web 服务」中填写用户名+密码并开启 8080 Web 服务后，重启设备，Web 服务又恢复为默认关闭（冷启动被重置）。

## 根因定位

- 开机自愈服务 `skin-selfheal.service` 调用 `webserver-selfheal.py`。
- 该脚本原实现把 `WS_DESIRED["services.webserver"]` 静态写死为 `"false"`，每次冷启动都会覆盖三份 `guisettings.xml`（主配置、`.kodi.FAILED`、`.kodi-data.persist/config`），因此用户开启态无法跨重启保持。
- 脚本本意是防 R58 之前 beta13 遗留的“免密强开”，但无条件写 false 误伤了用户合法开启（已认证 + 有用户名密码）的状态。

## 修复方案

修改 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/webserver-selfheal.py`：

- [x] 新增 `read_setting()`：兼容 `value="..."` 属性式、文本式 `>value<`、自闭合三种 guisettings 写法。
- [x] 新增 `webserver_keep_enabled()`：仅当 `services.webserver=true` 且 `services.webserverauthentication=true` 且 `services.webserverusername`、`services.webserverpassword` 均非空时，认定为用户主动开启的安全配置。
- [x] 新增 `webserver_desired(path)`：安全开启时保留 `services.webserver=true`；其余情况（默认关闭、旧 beta13 免密强开、缺用户名/密码、未显式开启认证、节点缺失）一律收敛为 `false`，同时保持 `services.webserverport=8080`、`services.webserverauthentication=true`。
- [x] 三份目标配置分别按各自内容判定，保留原有 `aud_cap` 音频透传自愈逻辑不变。
- [x] 同步更新 `skin-selfheal.sh` 调用处注释与脚本头部注释。
- [x] `main()` 入口加 `if __name__ == "__main__"` 守卫，便于单测导入；实际开机执行行为不变。

## 安全边界

- 新用户/默认配置仍为关闭，不会默认监听 8080。
- 旧版免密开启（`authentication=false` 或无密码）重启后仍会被收敛为关闭并强制开启认证，不放开免密通道。
- 端口仍固定为 8080，开启逻辑不变。

## 验证结果

- [x] 8 组单测场景全通过：安全开启保留 true；默认关闭、旧免密、无密码、无用户名、缺 authentication、缺节点均收敛 false；文本式标签安全开启同样保留 true；端口/认证始终收敛为 8080/true。
- [x] `python3 -m py_compile` 通过。
- [x] `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`（含 black/flake8/pylint/mypy/shellcheck/kdk）。
- [x] `bash scripts/smoke-test-dune`：`PASS=208 FAIL=0 SKIP=104`（无构建产物，镜像级项 SKIP）。

## 变更多文件

- `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/webserver-selfheal.py`
- `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/skin-selfheal.sh`
- `docs/fix/R120_WEBSERVER_PERSIST_FIX.md`
