# R137 Kodi 8080 Web 服务默认开启（kodi / kodi）

> **当前状态（2026-12-18 / R142 / beta62）**：本方案在 R140 曾一度回退为"默认关闭 + 认证"，
> 用户明确授权取消该红线，beta62 已**恢复本文件所述的默认开启 + kodi/kodi 口径**。
> 实现与本文件一致；selftest 版本随主线升至 v4.7。

## 需求与口径变化

用户明确要求：CoreELEC 新刷/升级后默认开启 Kodi Web 服务，端口 **8080**，认证开启，用户名 **kodi**，默认密码 **kodi**，避免首次使用 DuneRemote 时还要另找遥控器进 Kodi 设置开启。

此前 R58/R120 的口径是"默认关闭、开启需认证"；本版改为"**默认开启 + 强制认证 + 默认 kodi/kodi**"，作为便捷接入默认值。

> 安全提示：8080 为局域网明文 HTTP + Basic Auth。默认凭据 `kodi/kodi` 仅适合家庭可信局域网；设备处于不可信网络时，建议在 Kodi「设置 → 服务 → Web 服务」修改密码或关闭服务。该服务不应对公网直接做端口映射。

## 实现内容

1. **编译期默认模板** `projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml`
   - `services.webserver=true`
   - `services.webserverport=8080`
   - `services.webserverauthentication=true`
   - `services.webserverusername=kodi`
   - `services.webserverpassword=kodi`
   - 同步更新注释与"允许未知来源"段落里的历史口径引用。

2. **开机自愈/旧配置迁移** `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/webserver-selfheal.py`
   - 旧默认/未配置（`webserver=false` 且密码为空，或 setting 缺失）：迁移为 `true + 8080 + authentication=true + kodi/kodi`。
   - 旧免密残留（密码为空或 `authentication=false`）：保持开启，强制认证并补 `kodi/kodi`。
   - 已有非空密码：视为用户自定义配置：
     - 保留用户名（空则补 `kodi`）与密码原文；
     - `webserver` 开关跟随用户当前值（用户手动关闭后不会每次开机强行改回 `true`）；
     - 端口仍固定 `8080`，认证仍固定 `true`。
   - 写回 guisettings 时对属性值做 XML 转义（`html.escape`），避免自定义密码含 `&`、`<`、`"` 等字符时破坏 XML；`read_setting()` 读取时仍会还原。
   - 未改音频 `aud_cap` 自动切换逻辑。

3. **自检脚本** `packages/addons/script/dune-features/scripts/dune-selftest.sh` → **v4.6**
   - §9 判定口径同步为"8080 默认开启 kodi/kodi"：
     - `true` 且认证/用户名/密码齐全 → PASS（只显示用户名，不输出密码）；
     - `true` 但认证/凭据不完整 → WARN；
     - `false` → info（可能是用户手动关闭或旧配置尚未迁移）；
     - 已开启但 8080 不监听 → WARN 并保留 Kodi 日志复核提示。
   - 在线探测继续按 runtime 用户名/密码带 Basic Auth，密码含 XML 实体时先解码。

4. **注释与文档**
   - `skin-selfheal.sh`、`kodi-config` 中 8080 口径注释同步更新。
   - `scripts/smoke-test-dune` 增加 R137 断言与功能测试。

## 验证结果

- `python3 -m py_compile webserver-selfheal.py`、`sh -n` 改动脚本全部通过。
- `scripts/smoke-test-dune`：**PASS=245 FAIL=0 SKIP=104**（新增 3 项 R137 判据：模板默认值、自愈迁移/保留/XML 转义、selftest v4.6 PASS 且不输出密码；SKIP 为无构建镜像的镜像级判据）。
  - 自愈模拟覆盖：旧默认 false+空密码迁移 kodi/kodi；旧免密开启强制认证+补密码；自定义 `admin` / `s3cr&t` 保留且写回 XML 可重新解析；用户手动关闭+自定义密码保持关闭。
- `bash scripts/verify-kdk --strict`：kdk 3.4.0 / Kodi omega / skin.bluray，**errors=0 warnings=0 muted=512，PASS**。
- `xml_merge.py` 合并三层 guisettings 后校验：`webserver=true / 8080 / authentication=true / kodi / kodi`。
- `dune-selftest.sh --sysroot` 模拟：报告显示 `[PASS] Kodi webserver 配置`（认证=on，用户名=kodi，密码已设置），未输出密码。

## 未完成/真机待确认

- 当前环境仍无完整 CoreELEC 构建树与真机，**固件镜像尚未重新编译**，需构建后刷机确认：
  - 首次启动 `http://<CoreELEC-IP>:8080/jsonrpc` 使用 `kodi:kodi` 返回 `pong`；
  - `kodi.log` 出现 CWebserver 8080 监听记录；
  - 老用户 `/storage` 覆盖升级后旧 `webserver=false/空密码` 被迁移为开启，自定义密码/关闭状态保留；
  - DuneRemote 首次连接可直接连上 8080（或继续配置 9090 WebSocket）。