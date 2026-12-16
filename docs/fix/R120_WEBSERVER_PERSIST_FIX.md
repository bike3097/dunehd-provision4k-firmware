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

## 延伸检查与修复（2026-12-16 复查）

- [x] `dune-selftest.sh` 8080 自检修复：
  - 旧实现用 sed 只解析文本式 `>8080<`，标准属性式 `value="8080"` 被忽略；改用已有 `gs_value` 统一兼容两种写法。
  - `webserver=true` 且已开启认证时，curl 探测带 `-u 用户名:密码`，避免启用认证后 401 被误判为“8080 未监听”。
- [x] `audio-hotplug.py` 认证兼容：读取 runtime `guisettings.xml` 的端口与用户名/密码，JSON-RPC 请求附带 Basic Auth；用户在 Kodi 安全开启 8080 后，HDMI 热插拔音频策略推送仍可用（解析 XML 实体，密码含 `&` 等字符可正确编码）。
- [x] `kodi-config` 移除 R11 遗留的无条件强开透传/设备名块：该块在 `skin-selfheal` 之后运行，会把 R45 按 `aud_cap` 生成的 PCM-only 关闭策略重新覆盖为全开，导致 SDR 电视/立体声扬声器可能无声或触发 -77 重配；现统一由 `webserver-selfheal.py` 按 sink 能力动态生成。
- [x] `hdmi-recover.sh` 认证参数改为加引号直传 `-u`，修复密码含空格/特殊字符时 curl 参数被拆分的问题。

### 延伸验证

- [x] audio-hotplug Basic Auth 本地 mock 验证：读取属性式端口 + 用户名 `admin` + 密码 `s3cr&t`（XML 实体），8 项设置推送 `ok=8 fail=0`。
- [x] selftest mock 验证：属性式 `webserver=true` / 端口 8080 被正确识别为 PASS。
- [x] `sh -n` / `shellcheck -S error` 检查 `kodi-config`、`dune-selftest.sh`、`hdmi-recover.sh` 通过。
- [x] `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`。
- [x] `bash scripts/smoke-test-dune`：`PASS=208 FAIL=0 SKIP=104`。
