# R235：TinyPPI 2.13.0 升级、物理移除 2.7.6 与 8099 不可访问修复（beta90）

## 背景与目标

用户要求：确认坚持 NG 21.3 / Kodi 21 的最后兼容 TinyPPI 版本，升级并物理移除旧版插件，修复 TinyPPI 8099 Web 仪表板无法访问，同时保留 Dune 定制能力并完成两轮复测与文档交付。

- 旧日志证据：用户附件 `kodi.log` / `kodi_crash.log` 显示 `script.tinyppi v2.7.6 installed`、`TinyPPI: KodiMonitor started`，但没有 `script.tinyppi --> web: dashboard listening on`；说明当时运行的是 2.7.6，且 dashboard 未被开启监听。
- 上游版本结论：`CE-Repo/script.tinyppi` 的 `1cf129fa91c357a1926af96fd79f24de3608def4`（v2.13.0，2026-09-29）是最后一个兼容 Kodi 21 的版本，`addon.xml` 仍声明 `xbmc.python 3.0.0`、`platform all`、`AGPL-3.0-or-later`，依赖 `script.module.sidedata 1.6.0`（本仓库已是 1.6.0）。后续 commit `73bd053e58016ff493bbeeb207e166daa6686a5c` 改为 `xbmc.python 3.1.0` + Linux，2.13.1+ 不可用于 NG 21.3。

## 改动内容

### 1. 补丁重建（2.7.6 → 2.13.0）

- 在临时树 `/home/user/.doubao/agent_mode/workspace/r235-work/tinyppi-upstream` 将旧 Dune 补丁 rebase 到 2.13.0（父提交 `1cf129f`，合并提交 `31217fb`），逐项解决冲突。
- 2.13.0 结构变化：上游已内置 `TinyPPI.Service` 属性（`_PROP_SERVICE = "TinyPPI.Service"`），删除旧 0005；`core/settings.py` 缓存 addon handle；`mode_select.py` 新增 `_switch`/`_staged_switch`/`_switch_through_sdr`/`_apply_mode() -> bool` 与 `core.display.reset`；新增 `_DOLBY_VISION_LL_DISABLE/_YUV422`、`_DV_STATUS`、`_DV_OUTPUT_FORMAT`；旧补丁合成 DV 字符串 32519–32528 与上游新字符串 32519–32588 冲突，统一重编号 32600–32609。
- 保留的 Dune 能力与关键实现：
  - 内核为单节点未偏移枚举：bypass=5、IPT=0、TUNNEL=1、HDR10=2、SDR10=3、SDR8=4；`_DV_OUTPUT` 与 `_DVMODE` 均为 `/sys/module/amdolby_vision/parameters/dolby_vision_mode`；`_DV_OUTPUT_FORMAT` 保留 0/1=dv、2=hdr10、3/4=sdr；
  - `_DV_STATUS = "/sys/module/amdolby_vision/parameters/dolby_vision_status"`（Dune 4.9 内核实际节点待真机确认；读不到时 `_dv_status_off()` 按已完成处理，仅多约 50ms 等待）；
  - 补回冲突中丢失的 `_DOLBY_VISION_LL_DISABLE = "0"`、`_DOLBY_VISION_LL_YUV422 = "1"`；
  - `_probe_dv_Player_LED_setting` 使用 `coreelec.amlogic.dolbyvision.type`，`_player_led_mode` 判断 `in (1,2,4)`；
  - `_apply_mode(name) -> bool` 播放中只走原生 VS10 Action（不可用/非全屏/失败均返回 False 且不写 sysfs，fail-closed），非播放才走 `_MODES[name]()` 写 sysfs；`sdr8` 映射 `vs10.sdr`；
  - `overlay.py` 使用 2.13.0 的 `_dv_changed_color()`，条件 `dolby in hdr_type or synth_on`；
  - `snapshot.py` 适配 2.13.0 无 addon 参数签名，保留合成 DV 组（32600/32606）；
  - `properties.py` 用 `addon = settings.addon()`，保留 `TinyPPI.ShowSynthDvDetails` 与 `show_synth_dv_details`；
  - `script-tinyppi-main.xml` 保留上游新增 PVR Radio 等改动并应用 Dune 合成区块（32600/32606）；`en_gb`/`zh_cn` strings.po 追加 32600–32609 十条文案，`ar_sa/de_de/hu_hu` 保留 CoreELEC 21 文案修正。
- 补丁组织与物理清理：删除旧 0001–0006 六个补丁；新 `0001-dune-coreelec21-ng-rebase.patch`（82,862 字节，1987 行）覆盖除 settings.xml/monitor.py 外的 rebase 改动；新 `0002-dune-web-dashboard-and-settings.patch` 覆盖 settings.xml 与 monitor.py。已用 `/tmp/tp2130.tar.gz` 解包的新鲜 2.13.0 树顺序 `patch -p1` 验证 dry-run 与真实应用成功，应用后与合并树除 `__pycache__` 外一致。

### 2. 8099 无法访问修复

- 旧 R229 使用 `.dune_web_default_v1` 一次性迁移：若旧 profile 已存在 v1 标记而 `web_enabled=false`（或旧脚本默认 false 留下的状态），迁移直接跳过，8099 不会启动监听；旧日志只有 `TinyPPI: KodiMonitor started` 而无 `dashboard listening on` 正符合该场景。
- R235 将迁移标记升级为 `.dune_web_default_v2`（`special://profile/addon_data/script.tinyppi/.dune_web_default_v2`）：v2 标记不存在时，即使存在 v1 标记也强制重新写入 `web_enabled=true` 一次并记录 `dashboard enabled by Dune default (v2)`；v2 写入后，用户主动关闭仍被尊重。
- settings.xml 保持 `web_enabled` 默认 true；新增 `show_synth_dv_details` 设置（label 32604，默认 false）。
- 验证：stub 测试覆盖无标记迁移、有 v2 标记后尊重关闭，`WebDashboard.apply_settings()` 在 18099 端口真实监听并被 urllib 请求返回 HTTP 200；8099 真机实际监听待 beta90 镜像验收。

### 3. 物理移除旧版 2.7.6

- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-tinyppi/package.mk`：
  - `PKG_VERSION="1cf129fa91c357a1926af96fd79f24de3608def4"`、`PKG_SHA256="aa8dc61da686f1f6da91f6ec00228c661ef31f541a9f3db783c50f57aa685196"`、`PKG_LICENSE="AGPL-3.0-or-later"`，`PKG_LONGDESC` 注明 2.13.0 为最后 Kodi 21 / NG 21.3 兼容版；
  - `makeinstall_target` 先 `rm -rf ${INSTALL}/usr/share/kodi/addons/script.tinyppi` 再复制，并删除 `__pycache__`，确保 2.7.6 旧文件不会残留到 target/镜像安装树。
- 开机前 `packages/addons/script/dune-features/scripts/legacy-addons-stale-cleanup` 的 `BUNDLED_IDS` 已含 `script.tinyppi`：系统 addon 版本 >= 用户 `/storage/.kodi/addons/script.tinyppi` 时删除用户旧副本；删除低于系统版的 `/storage/.kodi/addons/packages/script.tinyppi-*.zip` 与 `/storage/.kodi/addons-backup-stale/script.tinyppi-*`；保留 `addon_data` 用户配置、符号链接和更高用户版本。
- 本轮未改清理脚本逻辑（既有规则已覆盖 TinyPPI），新增自检 20m 对旧系统目录、旧用户副本、旧包缓存、旧备份逐个判 FAIL，并读取 `/storage/.kodi/temp/legacy-addons-cleanup.log` 留证。

### 4. 自检、门禁与文档

- `dune-features` 1.0.8 → 1.0.9；`dune-selftest` v6.0 → v6.1：
  - 20j-6 迁移标记检查改为 `.dune_web_default_v2`，提示 v2 语义；
  - 新增 20m：系统 TinyPPI 版本必须为 2.13.0；核验 `mode_select.py` 的 sysfs 节点/DV_TYPE/未偏移枚举/sdr8 原生动作/全屏门禁；核验 `dvinfo.py` 合成字段与 `show_synth_dv_details`；核验无 2.7.6 旧版残留；
  - 旧 v1 标记 + `web_enabled=false` 在 v6.1 判 FAIL（v2 迁移未执行）。
- `scripts/smoke-test-dune`：版本断言更新为 beta90 / dune-features 1.0.9 / dune-selftest v6.1；mock 安装树更新为 2.13.0 结构与 v2 标记，并新增旧版/旧缓存/旧备份、仅 v1 标记负向场景；新增 R235 补丁/版本/文档静态门禁。
- 版本：`options` 升 `1.0.1R1beta90`；新增 `release-notes-1.0.1R1beta90`、`docs/fix/R235_tinyppi_2.13.0_upgrade.md`、`docs/wb-followup-R235.md`；更新 `README.md`。

## 复测与验证结果

修复与实现完成后按相同环境连续执行两轮，结果一致：

| 检查项 | 第 1 轮 | 第 2 轮 | 说明 |
|---|---|---|---|
| 2.13.0 tarball SHA256 | `aa8dc61d...` 一致 | 一致 | `/tmp/tp2130.tar.gz`，与 package.mk `PKG_SHA256` 一致 |
| 新鲜 2.13.0 + 两个补丁 `patch -p1` | dry-run 与真实应用成功，15 文件 | 同左 | 0 `.rej/.orig`；应用结果与临时合并树 `diff -rq`（排除 .git/__pycache__）一致；`compileall` 与 2 个 XML 良构通过 |
| TinyPPI Python stub 测试 | `ALL OK` | `ALL OK` | 覆盖 mode_select 常量 5/0/1/2/3/4、播放中仅原生 Action 不写 sysfs、非播放 sysfs、LL 写值、DV_TYPE 探测、合成 DV、snapshot、8099 v1→v2 迁移与 v2 后尊重关闭；WebDashboard 在 18099 实际监听并返回 HTTP 200 |
| `scripts/lint.sh -v` | `FAIL=0 SKIP=0` | `FAIL=0 SKIP=0` | Python 48（py_compile/pyflakes/flake8/pylint/black/mypy）、Shell（bash -n/dash -n/shellcheck）、C（cppcheck/clang-tidy/host 与 aarch64 ASan+UBSan 各 8 组）、kdk `errors=0 warnings=0 muted=0`；aarch64 使用 `/home/user/.local/crossroot` 临时 PATH wrapper，不改仓库 |
| `scripts/smoke-test-dune` | `PASS=341 FAIL=0 SKIP=113` | `PASS=341 FAIL=0 SKIP=113` | 更新 selftest v6.1 mock（2.13.0 正/负、旧 2.7.6 与旧包/备份、仅 v1 标记判 FAIL）、R235 补丁/版本/文档门禁；SKIP 为无 WB 构建产物镜像级判据 |
| 真实 aarch64 交叉编译 / 镜像 / 真机 | 未执行 | 未执行 | 本机无 WB 构建环境；`compile_check_all.sh` 等需 WB 完整树执行 |

- 说明：当前开发机无系统 `aarch64-linux-gnu-gcc` / `qemu-aarch64` PATH，使用 `/home/user/.local/crossroot` 临时 wrapper 跑通 `scripts/lint.sh -v` 的 aarch64 ASan+UBSan 8 组参数；仓库脚本与镜像不依赖该 wrapper。
- 说明：`scripts/lint.sh -v` 首次在未配置 wrapper 时 `SKIP=1`（仅缺 aarch64 交叉工具链）；配置后连续两轮 `FAIL=0 SKIP=0`。

## 覆盖边界与待 WB/真机确认

- 本机无 WB 构建环境：**beta90 未执行真实交叉编译、未出镜像、未真机验证**；2.13.0 与 Kodi 21.3 的真实运行兼容性只做了源码/stub 测试，需 WB 构建与真机验收确认。
- 8099 的 v2 迁移仅在 selftest mock 与 Python stub 中验证；真机需确认 `kodi.log` 出现 `script.tinyppi --> web: dashboard listening on` 且浏览器/curl 访问 `http://<盒子IP>:8099/` 返回页面。
- `_DV_STATUS = /sys/module/amdolby_vision/parameters/dolby_vision_status` 在 Dune 4.9 内核上是否存在未确认；若不存在，`_dv_status_off()` 会按已完成处理并有约 50ms 等待，不影响功能但需真机核对。
- v2 迁移会覆盖旧 v1 标记下 `web_enabled=false` 的状态一次（为修复 8099 必须的取舍）；v2 后再手动关闭会被尊重，属于预期行为。
- 旧版清理依赖系统 addon 已安装 2.13.0（开机前清理脚本需要读取系统 addon.xml 版本）；全新刷机与 OTA 场景均需真机核对 `legacy-addons-cleanup.log` 与 `/storage/.kodi/addons/script.tinyppi` 是否移除。
- 历史文档 `docs/fix/R229_tinyppi_8099_dashboard.md` 与 beta84–beta89 release notes 仍记载旧 0006/v1 体系，属于历史记录不改写；当前有效口径以本报告与 beta90 release notes 为准。
