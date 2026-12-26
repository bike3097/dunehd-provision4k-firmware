# BETA107 WB 专属处理回执（beta106–beta107 累计增量构建与真机验收）

> 版本：`1.0.1R1beta107`（分支 `coreelec-21-cpm`，HEAD `86becb0268`）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-26
> 对应交接单：`docs/wb-followup-R261.md`、`docs/wb-followup-R262.md`；门禁与推送记录：`docs/fix/R261_checks_push_log.md`、`docs/fix/R262_checks_push_log.md`

## 一、beta106–beta107 累计改动（相对 beta105）

| 轮次 | 范围 | 核心内容 |
|---|---|---|
| R261 / beta106 | 快进快退、截屏、冷启动、AC3 | 全链路 `SmallSkipForward/Backward` 单次 30s 步进（`zz-bluray-playback.xml`、`VideoOSD.xml`、`PlayerControls.xml`），消除 `seeks=54 resets=42` 倍速风暴与 decoder timeout；新增 `kodi-132-r261-screenshot-overlay-only.patch`（240 行），移除 `/dev/amvideocap0`/GE2D 视频层抓取，只输出干净 GL GUI/字幕覆盖层+黑底并打 `R261 clean overlay screenshot`；物理删除 103.20.56.42/4.9.255 预编译 `dhdpci.ko` overlay，改由 `ap6xxx-aml` 101 源码 c952e407 与 4.9.269 同树构建；`smp-affinity.sh`（dirname 修 EIO）、`boot-trace.sh`（每 4 轮 sync）、`skin-selfheal.sh`（隔离非法 settings.xml）、`40-r256-io-tuning.rules`（去 `nr_requests=128`）；`dune-control` AC3 RPC 不可见回退 `guisettings.xml`；`dune-selftest v6.7` 新增 20s 与 DHD 版本/`WARNING: CPU:`/`Call trace:` 检查 |
| R262 / beta107 | 续播按钮、历史去重、硬件探测 | 新增 `kodi-133-r262-resume-button-visibility.patch`（30 行），`CGUIDialogVideoInfo::Update()` 按 `GetResumePoint().IsPartWay()` 显式 `SET_CONTROL_VISIBLE/HIDDEN` + `ENABLE/DISABLE` id=9；皮肤 `DialogVideoInfo.xml` 删除 `<visible>ListItem.IsResumable</visible>`；`ess-hw-detect.sh` 修复 `/dev/fb1` 误报 `fip_display=present` 与 `led_indicator` 误报，改为识别真实 FIP/VFD 节点及 `strip-blue/red/green`、`*-0045`；`dune-selftest v6.8` 新增 20s 续播按钮显隐与 4Pro 硬件探测准确性检查；DuneRemote v1.5.1（versionCode 30，tag `DuneRemote-v1.5.1`，独立 `duneremote-app` 分支，未打包进镜像、站点无 App 专区） |

## 二、重要口径（延续 beta103）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级），设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **32 个**（101.50…131、132、133、dovi-cmv40-compat）、皮肤 `2.0.0~rc175`、`dune-control 1.0.17`、`dune-features 1.0.14`、`dune-selftest v6.8`。
- `CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留，保证 `ap6xxx-aml/dhdpci.ko` 的 `__might_sleep` 有对应内核导出；DTB `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）不变。
- 截屏定案：仅输出干净 GL GUI/字幕覆盖层+黑底，**不包含影片画面**，不恢复 amvideocap/GE2D 视频层回退。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、WB 增量编译执行记录

- 日志目录：`/workspace/cache/beta107-build-20261226/`（`release.log`、`mkimage.log` 及 11 项门禁日志）。
- `scripts/image release`：exit 0（21m42s）；`scripts/image mkimage`：exit 0（1m07s）。
- 深哈希变化自动触发 `kodi`、`ap6xxx-aml`、`dune-features`、`skin.bluray` 等重编：
  - `kodi-132-r261-screenshot-overlay-only.patch`、`kodi-133-r262-resume-button-visibility.patch` 零 fuzz 应用；源码树 `ScreenshotAML.cpp` 含 `R261 clean overlay screenshot`（1 处），`GUIDialogVideoInfo.cpp` 含 `GetResumePoint().IsPartWay()` 显式显隐（533–544 行）。
  - `ap6xxx-aml` 101 源码 c952e407 同树重编 `dhdpci.ko`，镜像 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`，未定义符号 `__might_sleep`/`__local_bh_enable_ip` 均由当前内核导出（Module.symvers 含 `__might_sleep`），仓库 filesystem 下 103 预编译 overlay 已物理删除。
  - 镜像 `/etc/os-release` `VERSION="1.0.1R1beta107"`、`/etc/release-notes` 首行为 beta107；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.8"`；901 个 `.ko` 模块，无未知符号。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 32 内置补丁零 fuzz，47/47 通过（rc=0） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=484 FAIL=0 SKIP=29（含 R261/R262 新增断言） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `skin_button_contract.py` | PASS / PASS（78 checks） |
| `kodi-theme-bluray/verify/skin_audit.py` | 全部通过（focus 203 失败 0） |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |

## 五、发布产物与站点上线回填（2026-12-26）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta107.tar` | 273,848,320 | `25ced4f98bb0aa2159a92b02933964fc9b82ed6141a07e19ae760604a4e28413` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta107-Generic.img.gz` | 250,007,819 | `3c698b72824166c42e8ecb6b6e6cd282fe2904dc45f1edd7e3709af494037ca5` |
| `dune-selftest.sh` / `dune-selftest.txt`（v6.8） | 194,xxx | `c7c61bbee91734fc315d86a5d68c467de11e175f1a30fd3e7d61f12f0e5c0c4e` |
| `Image.lzo` | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |
| `kodi.bin` | — | `005eed9b6b4623f30421c7f7ead7cc9b4eb983e29e9f70c37605b608944e1fae` |

- 站点 `/workspace/firmware-site`：发布页、`log-paths.html`、更新日志、真机回归矩阵（新增第 34 条）同步 beta107 / v6.8；自检脚本更新为 v6.8；beta105 旧包撤下（404）。
- 线上校验：发布页、日志路径页、回归矩阵、自检脚本与 beta107 双包 HTTP 200，beta105 旧包 404。

## 六、真机验收清单（刷入 beta107 后逐项回填）

### 6.1 启动、升级与基础健康
1. 版本与自检：确认 `1.0.1R1beta107`、皮肤 `2.0.0~rc175`、`dune-selftest v6.8`；`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`，20s 全 PASS（含 R261/R262 项）。
2. 冷启动 10 次：全部进桌面；`dmesg` 无 `disagrees about version of symbol`、`WARNING: CPU:`、`Call trace:`；WiFi 载荷 `modinfo /usr/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` vermagic 4.9.269，WiFi 5G 可连且长播不锁死。
3. `/storage/.kodi/userdata` 与 `/storage/.config/dune-settings/` 升级后保留；`systemctl --failed` 为空。

### 6.2 R261（快进快退、截屏、启动、AC3）
4. 快进快退：播放中按遥控快进/快退各一次，再连按 3 次 → 每次立即 ±30s 且保持 1x、无需暂停；`kodi.log` 无 `seeks=54 resets=42`、`decoder timeout`、`OutputPicture timeout`。
5. 截屏：播放 4K 10bit/DV 影片截屏 1 张 → 无彩条/噪点/脏块（黑底+OSD/字幕）；`kodi.log` 有 `R261 clean overlay screenshot`。
6. AC3：设置→音频开关 AC3 转码 → 未开直通时提示开启直通，无 `Invalid params` WARN；开直通后读写正常。
7. 启动脚本：USB 键鼠与 U 盘正常枚举；`/proc/irq/N/smp_affinity` 可写无 EIO；无 `nr_requests` 无效 udev 报错。

### 6.3 R262（续播按钮、历史去重、硬件探测）
8. 详情页续播按钮：播放电影 30 秒后停止，回到 FilteredMovies/Kodi 影视库打开详情 → 显示「继续播放」并可从断点继续；未播放/看完影片只显示「播放」。
9. 历史去重（需 DuneRemote v1.5.1）：「谍网追凶」仅一张电影卡、「大闹天宫」仅一张电影卡（有海报、电影角标）。
10. 历史续播：点击历史中电影/剧集/其他，实际从卡片时间继续，无「自动跳转失败」误报。
11. 硬件探测：dune-control → 高级 → 硬件探测 → `ess_dac=not_present`、`fip_display=not_present`、`usb_vfd=not_present`、`led_indicator=present`。

### 6.4 回归
12. 回归矩阵第 34 条全项通过，第 33、32、31、30、29、28 条无退化。
13. 异常回传：`dune-logs-v6.8-*.tar.gz`、`dmesg`、`kodi.log`、`dune-control.log` 及问题截图。

## 七、回滚与边界

- 如 beta107 出现阻断，可按站点历史版本刷回 beta105（旧包已从站点撤下，需从源码 `target/` 或备份取回）；升级与回滚均不清 `/storage/.kodi/userdata`。
- 本轮只做固件；DuneRemote v1.5.1 由 `duneremote-app` 分支独立发布，未打包进镜像，站点无 App 专区。
- 真机验收未执行，上述 #1–#13 与回归矩阵第 34 条须由真机回填后方可结项。
