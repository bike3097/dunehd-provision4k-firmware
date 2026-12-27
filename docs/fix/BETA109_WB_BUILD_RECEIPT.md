# BETA109 WB 专属处理回执（beta108–beta109 累计增量构建、代码审计与真机验收）

> 版本：`1.0.1R1beta109`（分支 `coreelec-21-cpm`，HEAD `abbe4f7e26`）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-27
> 对应交接单：`docs/wb-followup-R263.md`、`docs/wb-followup-R264.md`；审计与门禁记录：`docs/fix/R263_code_audit.md`、`docs/fix/R264_cleanup_audit.md`、`docs/fix/R263_checks_push_log.md`、`docs/fix/R264_checks_push_log.md`

## 一、beta108–beta109 累计改动（相对 beta107）

| 轮次 | 范围 | 核心内容 |
|---|---|---|
| R263 / beta108 | 全量代码审计与公共模块收口 | 新增 `packages/addons/script/dune-control/state_store.py`：`default_path()`/`load_json()`/`save_json()` 统一 0700 目录、0600 文件、fsync、原子替换与失败清理；`emby_rules.py`、`emby_writeback.py`、`live_assistant.py`、`player_memory.py` 改调用公共模块消除四份重复落盘代码，`service.py` 三个播放结束回调收口 `_finish_playback()`；`smp-affinity.sh` 删死变量 `SMP`、改 `find \| while IFS= read -r` 并补进 `lint-scope.txt`；`scripts/skin_button_contract.py` 复用 `skin_xml_expand.py` 的 include 展开；`kodi-104-fix-dovi-rpu-writen-uint64.patch` 补 `BitstreamIoWriter.h` 的 `#include <cstddef>` |
| R264 / beta109 | 死代码/死文件清理与绝对路径规范化 | `state_store.py` 新增 `temp_dir()`/`temp_path()`（基于 `tempfile.gettempdir()`），`emby_writeback.py` 默认锁路径与 `default.py` 播控锁目录改走系统临时目录（保留 `DUNE_EMBY_LOCK_PATH`/`DUNE_CONTROL_LOCK_DIR` 覆盖）；`verify-addon-filteredmovies` 临时审计日志改入 `mktemp -d`；`strm-probe.py` 未使用回调参数加 `_` 前缀；69 个文档构建机绝对路径规范化为相对路径/`~/...`；清理并忽略 `.mypy_cache`/`.ruff_cache`/`__pycache__` |

两轮均为代码审计修复与内部模块整理，**无新增 UI/功能行为变更**；`dune-control 1.0.17`、皮肤 `2.0.0~rc175`、`dune-features 1.0.14`、`dune-selftest v6.8` 版本不变。

## 二、重要口径（延续 beta103 / beta107）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级），设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **32 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；DTB `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）不变。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 c952e407 与 4.9.269 同树构建，镜像 vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`。
- 截屏定案不变：仅输出干净 GL GUI/字幕覆盖层+黑底（不含影片画面），不恢复 amvideocap/GE2D 视频层回退。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta109-build-20261227/`（`release.log`、`mkimage.log` 及 11 项门禁日志）。
- `scripts/image release`：exit 0（13m42s）；`scripts/image mkimage`：exit 0（1m23s）。
- 深哈希变化自动触发 `kodi`（补丁 104 头文件修复 + 其余 31 补丁）、`dune-control` 重编：
  - `kodi-104` 零 fuzz 应用，源码 `xbmc/utils/BitstreamIoWriter.h` 第 11 行含 `#include <cstddef>`。
  - 镜像 `/usr/share/kodi/addons/script.dune-control/state_store.py` 含 `def temp_dir`/`def temp_path`；`emby_writeback.py` 锁路径用 `state_store.temp_path(`、无写死 `/tmp` 锁；`/usr/lib/coreelec/smp-affinity.sh` 可执行且无 `SMP=` 死变量。
  - `/etc/os-release` `VERSION="1.0.1R1beta109"`、`/etc/release-notes` 首行为 beta109；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.8"`。

## 四、WB 侧代码审计复核与门禁修复

对 R263/R264 审计结论做 WB 构建机侧独立复核：

1. 自研源码与文档中无构建机主目录/工作区/root 绝对路径残留（`special://home/addons` 为 Kodi URI、设备运行时 `/storage`/`/sys`/`/proc`/`/dev`/`/usr`/`/etc` 契约保留）；`dune-control` 无写死 `/tmp` 锁路径；`git diff --check` 0。
2. **发现并修复 1 项 WB 构建机特有的门禁误报**：`scripts/smoke-test-dune` 的 R264 检查遍历整个仓库（仅排除 `.git`）断言无 `.orig/.rej/.bak`，WB 构建机上有仓库根 2 个历史遗留未跟踪 `.orig` 备份（`backup-config-path.orig`、`backup-dtb.conf.orig`，Dec 6 遗留、git 未跟踪、无引用）及构建树 `build.DuneHD-Amlogic-ng.arm-21/` 内 210 个上游 patch 自动生成的 `.orig`，导致 `smoke` 与 `ci-local` 误报 FAIL。处理：删除 2 个历史遗留 `.orig`，并将门禁遍历排除 `build.*` 构建树目录（构建产物非源码残留，git 跟踪中 `.orig/.rej/.bak` 为 0）。修复后重跑 `smoke` PASS=486 FAIL=0、`ci-local` FAIL=0 SKIP=0。

## 五、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 32 内置补丁零 fuzz、47/47 通过（rc=0） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=486 FAIL=0 SKIP=29（含 R263/R264 新增断言） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `skin_button_contract.py` | PASS / PASS（78 checks） |
| `kodi-theme-bluray/verify/skin_audit.py` | 全部通过（focus 203 失败 0） |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0（含 Ant `validate audit kdk lint`） |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |

## 六、发布产物与站点上线回填（2026-12-27）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta109.tar` | 273,848,320 | `9ea107ba391260c85bde992b69a78be2cece1631265b7cee28fce03478d39f86` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta109-Generic.img.gz` | 250,013,487 | `2eb9aecfed2b383a58a0b9f8980987e6b058612c18cdfe374605802ddd6fd094` |
| `dune-selftest.sh` / `dune-selftest.txt`（v6.8，不变） | 199,435 | `c7c61bbee91734fc315d86a5d68c467de11e175f1a30fd3e7d61f12f0e5c0c4e` |
| `Image.lzo`（不变） | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |
| `kodi.bin` | — | `54c47677c07ac81da17936e0094a9470d3c1f9ccdb7aa5f26794d7819e3536f6` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、更新日志、真机回归矩阵（新增第 35 条）、`log-paths.html` 同步 beta109 / v6.8；beta107 旧包撤下（404）。
- 线上校验：发布页、日志路径页、回归矩阵、自检脚本与 beta109 双包 HTTP 200，beta107 旧包 404。

## 七、真机验收清单（刷入 beta109 后逐项回填）

beta108/beta109 无新增用户可见行为，按 beta107 验收清单回归基础能力，并重点确认 dune-control 状态落盘与临时锁：

1. 版本与自检：确认 `1.0.1R1beta109`、皮肤 `2.0.0~rc175`、`dune-selftest v6.8`；`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`，20s 全 PASS。
2. 冷启动与 WiFi/DHD：`dmesg` 无 `disagrees about version of symbol`、`WARNING: CPU:`、`Call trace:`；WiFi 5G 长播不锁死、SSH 正常；`modinfo /usr/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` vermagic 4.9.269。
3. R261/R262 回归：快进快退每次 ±30s 保持 1x；4K/DV 截屏干净（黑底+OSD/字幕、`R261 clean overlay screenshot`）；详情页有断点显示「继续播放」；硬件探测 `ess_dac=not_present`/`fip_display=not_present`/`usb_vfd=not_present`/`led_indicator=present`。
4. R263/R264 重点：dune-control 设置页播控命令（播放控制锁在系统临时目录创建/释放）、Emby 回写锁（`$TMPDIR/dune-emby-writeback.lock` 或 `/tmp/dune-emby-writeback.lock` 正常创建/释放）、设置备份/恢复、Emby 规则写入与播放记忆读写正常；`/storage/.kodi/userdata` 与 `/storage/.config/dune-settings` 升级后保留。
5. 回归矩阵第 35、34、33、32 条全项通过；`systemctl --failed` 为空。
6. 异常回传：`dune-logs-v6.8-*.tar.gz`、`dmesg`、`kodi.log`、`dune-control.log` 及问题截图。

## 八、回滚与边界

- 如 beta109 异常，可回滚本轮提交并恢复 `DUNE_RELEASE_TAG="1.0.1R1beta107"`；用户数据目录 `/storage/.kodi/userdata`、`/storage/.config/dune-settings` 不清理、不迁移。
- 本轮只做固件；真机验收未执行，上述 #1–#6 与回归矩阵第 35 条须由真机回填后方可结项。
