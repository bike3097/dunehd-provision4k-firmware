# 8080 Web 服务口径恢复：默认开启 + kodi/kodi 审核与编译验证记录（2026-12-18）

> 本轮范围：用户明确授权"取消 8080 端口红线，默认开启，用户名/密码默认 kodi"，撤销 R140 的"默认关闭 + 认证"回退，恢复 R137 的"默认开启 + kodi/kodi"口径。
> 结论先行：配置层 7 文件变更完成，自愈逻辑 4/4 单测通过，门禁全 PASS，增量编译 exit=0，镜像内实测 webserver=true + kodi/kodi，双包校验 PASS。提交 `bf8f429611`，beta62 未发布。

## 1. 需求与决策

- 用户授权取消长期红线中的"8080 默认关闭"，改为默认开启，凭据默认 kodi/kodi。
- 技术决策：采用 R137 原设计（默认 true + kodi/kodi，用户已自定义的非空密码或手动关闭选择跨重启保留），**而非每次强制覆盖**——既满足"默认 kodi/kodi"，又尊重用户改过的设置，避免自愈脚本把用户配置冲掉。
- 保留 R137 之后的改进（XML 转义 `_xml_escape`、迁移健壮性）。
- 认证恒 `true`，端口恒 8080；`aud_cap` 音频透传逻辑未动；未改 dovi blob / dtb / Kodi C++ / FastVFS 补丁。

## 2. 变更清单（7 文件）

| 文件 | 改动 |
|---|---|
| `devices/Amlogic-ng/kodi/guisettings.xml` | `webserver=false→true`，`password 空→kodi`，认证保持 true、端口 8080，注释改默认开启口径 |
| `devices/Amlogic-ng/.../webserver-selfheal.py` | 恢复 R137 默认开启逻辑；删除回退函数 `webserver_keep_enabled`；保留 `_xml_escape` |
| `packages/mediacenter/kodi/scripts/kodi-config` | 注释恢复 R137 口径 |
| `packages/addons/script/dune-features/scripts/dune-selftest.sh` | v4.7 第 9 节判据 / 提示 / 报告头恢复默认开启预期（版本号保留 4.7） |
| `scripts/smoke-test-dune` | 8080 断言块恢复默认开启 kodi/kodi 预期（含脱敏断言：`selftest` 不输出 `kodi:kodi`） |
| `docs/fix/R137_WEBSERVER_DEFAULT_ENABLED.md` | 标注 beta62 已恢复本方案（R140 曾回退，R142/beta62 恢复） |
| `release-notes-1.0.1R1beta62` | 新增一节说明 8080 恢复 + 安全提示 |

## 3. 自愈脚本逻辑（4/4 单测通过）

| 场景 | 期望 | 结果 |
|---|---|---|
| 旧默认（关闭 + 空密码） | 迁移为 true + auth=true + kodi/kodi | PASS |
| 旧免密开启 | 保持开启，强制认证并补 kodi/kodi | PASS |
| 用户自定义非空密码（含 `&`） | 保留用户名/密码与开关，XML 转义后可解析 | PASS |
| 用户手动关闭 + 自定义密码 | 保留关闭与密码 | PASS |

- `authentication` 恒 true；端口恒 8080；XML 写回转义正确（密码含 `& / < / "` 不破坏 XML）。
- 复验方式：`python3 -W error` 编译 + `importlib` 加载模块直接调用 `webserver_desired()` / `heal()` 断言。

## 4. 门禁

| 检查项 | 结果 |
|---|---|
| `scripts/smoke-test-dune` | PASS=351 / FAIL=0 / SKIP=30 |
| `scripts/lint.sh -v` | PASS，FAIL=0，SKIP=2 |

smoke 中 8080 三项核心断言：
- `[PASS] 8080 默认 guisettings: 已开启 + 认证 + kodi/kodi`
- `[PASS] 8080 webserver-selfheal: 旧默认迁移 kodi/kodi、免密强制认证、自定义凭据/关闭保留且 XML 转义正确`
- `[PASS] selftest v4.7 识别默认 8080 配置为 PASS 且不输出密码`

## 5. 编译验证（增量编译，exit=0，327/327）

- 选择增量编译的理由：本次改动全在配置层（guisettings 经 `xml_merge` 合并进 kodi 包、自愈脚本 / selftest 经 filesystem 拷贝进镜像），未改 Kodi C++ / FastVFS 补丁，无需 clean Kodi；CoreELEC stamp 深度哈希会检测到配置输入变化并重打包。
- 镜像 `image/system/usr/share/kodi/config/guisettings.xml` 实测：
  - `services.webserver=true` / `port=8080` / `authentication=true` / `username=kodi` / `password=kodi`；
- 镜像 `image/system/usr/lib/libreelec/webserver-selfheal.py`：含 `WS_DEFAULT_PASSWORD="kodi"` 与迁移逻辑，无回退函数。
- `scripts/image mkimage` exit=0，img.gz 重生成。
- `scripts/build-dune-dual --verify`：升级包 tar / 固件包 img.gz 全 PASS，sha256 OK，MBR=55aa，DTB 与源一致（红线"不动 dtb"保持）。

## 6. 状态、待验与安全提示

- 本地提交 `bf8f429611`，**未推送、未发布**（本轮推送另行执行，见交付通报）。
- 真机待验证：刷机 / OTA 后 `curl 8080/jsonrpc` 用 kodi/kodi 可认证访问；`kodi.log` 出现 CWebserver 8080 监听；`webserver-selfheal` 对旧配置迁移正确。
- 安全提示：8080 为局域网明文 HTTP + Basic Auth，默认 kodi/kodi 仅适合家庭可信局域网；不可信网络应改密码或关闭，勿对公网端口映射。

## 关键证据文件（均在 `cache/wb-8080-20261218/`，gitignore 不入库）

- `smoke.log`（PASS=351，含 8080 三断言）、`lint.log`
- `image-release.log`（增量编译 327/327）、`mkimage.log`
- `dual-verify.log`（双包 PASS）
