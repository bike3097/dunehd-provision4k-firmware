# R160 拉取 beta66 最新提交审计 + 真机自检脚本 v4.9 对齐

日期：2026-12-19

## 1. 拉取与上游提交检查

- 拉取分支：`coreelec-21-cpm`
- 拉取前 HEAD：`cdff8a9363`
- 拉取后 HEAD：`6230c1a71d`
- 新增提交：
  - `90d572a0c2` `release: beta66 升版本标签并更新发布说明(R156-R159 首次入产物)`
  - `6230c1a71d` `docs: R159 beta66 全量重编与 R156-R159 入产物门禁审计回执(327步/16-16/378/双包SHA)`

检查结论：**未发现阻断性问题**。

- `options` 的 `DUNE_RELEASE_TAG` 已从 `1.0.1R1beta65` 升为 `1.0.1R1beta66`，与新增 `release-notes-1.0.1R1beta66` 一致。
- beta66 发布说明与源码版本一致：`skin.bluray 2.0.0~rc139`、`script.dune-control 1.0.7`；R156/R157/R158/R159 描述与本仓库实现一致。
- 构建回执 `docs/audit-R159-beta66-fullbuild-release-20261219.md` 记录：327/327 构建通过、`compile_check_all` 16/16、smoke `PASS=378 FAIL=0 SKIP=30`、双包 SHA256 已归档、R158/R159 `post_patch` 无 WARN、`dbus_bluez.pyc` 反编译已确认 `RequestPasskey(self, device, reply)`；本机无构建产物/镜像，无法独立复核构建机数值，保持“WB 报告值”口径。
- 已知事实（非新缺陷，回执 §3 已记录）：beta66 当前未打包 `kodi-tmpfs-log`，因此 R157 对 `kodi-tmpfs-log-up/down` 的路径修复在该镜像中无运行产物；源码修改本身正确。真机自检 v4.9 对该包缺失按 INFO 跳过，不误报 WARN/FAIL。
- 未发现需要对 WB 新提交做回滚或追加代码修复的问题。

## 2. 真机自检脚本升级 v4.8 → v4.9

更新文件：`packages/addons/script/dune-features/scripts/dune-selftest.sh`（`SELFTEST_VER="4.9"`），新增 `20g. R156-R159 修复上线核验 (beta66+)`：

1. **R156 快速操作卡死修复**
   - 皮肤 `skin.bluray` 版本必须 `rc139+`；
   - `Home.xml` 不再使用高频 `Skin.SetString(home.section/media.root)`，含 `SetProperty(home.section,...)`、`SetProperty(media.root,...)`；
   - `Settings.xml` 不再使用 `Skin.SetString(settings.cat)`，含 `SetProperty(settings.cat,...)` 与 `Window(settings).Property(settings.cat)` 读取；
   - `Variables.xml` 读取 `Window(home).Property(home.section)` 与 `Window(home).Property(media.root)`；
   - `dune-control` 1.0.7+ 且含 `fcntl.flock`、`_PLAYBACK_COOLDOWNS`、`setProperty("media.root"` 等防连按/窗口属性标记。
2. **R157 自研审计修复**
   - `sshd-default-on.sh` 含 `sshd.default-created` 标记与已关闭分支；运行态检查 `/storage/.cache/services/sshd.default-created`；
   - `dune-rollback.sh` 含 `ensure_conf` 调用与 `exit $?`；
   - `dv-tune.sh` 含“偏好已保存: $CFG_FILE”和 dry-run 偏好保存日志；
   - `kodi-tmpfs-log-up/down.sh` 若存在，默认 `KODI_RUNTIME_CONF:=/run/kodi-tmpfs-log.env` 且不再指向 `/run/libreelec/kodi.conf`；不存在则按 beta66 未打包 INFO 跳过。
3. **R158 向导 UI**
   - 查找已安装 `service-CoreELEC-Settings-wizard.xml`，校验 1406/1407 两个 radiobutton 均含 `font13_title`、`white`、`aligny=center`。
4. **R159 上游修复**
   - 只读反汇编已安装 CoreELEC-settings 的 `dbus_bluez*.pyc` / `dbus_obex*.pyc`，确认 `RequestPasskey` 与 `AuthorizePush` 的 `co_argcount=3`（self + device/transfer + reply）；无 python3/无 pyc 时按 INFO 跳过，不误报。

同步更新 `scripts/smoke-test-dune`：新增 v4.9 静态契约断言与正/负向 mock 回归（正向全部 PASS；负向旧皮肤/旧 dune-control/缺 SSH 标记/旧回滚/旧调校/旧 tmpfs 路径/未对齐向导/缺 reply 形参均触发 WARN）。

## 3. 验证结果

| 检查 | 结果 |
|---|---|
| `sh -n packages/addons/script/dune-features/scripts/dune-selftest.sh` | 通过 |
| `shellcheck -S warning`（selftest / smoke） | 0 告警 |
| 空 `--sysroot` mock 运行 selftest v4.9 | rc=0，stderr 0 字节，20g 缺失项按 INFO 跳过 |
| `./scripts/smoke-test-dune` | `PASS=265 FAIL=0 SKIP=112`（新增 v4.9 3 条 PASS；112 条为无镜像产物 SKIP） |
| `bash scripts/lint.sh` | `FAIL=0 SKIP=1`（仅 aarch64 交叉 ASan 工具链缺失） |

说明：本机未构建新镜像，v4.9 需要下次构建进入镜像，或直接真机运行独立脚本；beta66 镜像内仍为 v4.8，不影响独立脚本真机验收。