# BETA91 WB 构建与发布回执

日期：2026-12-24
目标版本：`1.0.1R1beta91`（`skin.bluray 2.0.0~rc169`、`script.dune-control 1.0.15`、`script.tinyppi 2.13.0`、`dune-features 1.0.10`、`dune-selftest v6.2`，Kodi 21 个内置补丁）
基线：`85be878af07b1f79358fbb0ff2e6dad8b483b339`（R236，含累计未构建的 R227–R235 / beta83–beta90）
交接单：`docs/wb-followup-R236.md`；本轮问题总结与修复结果：`docs/fix/R227-R236_issue_summary_and_fixes.md`

## 一、构建执行

1. 拉取双远端最新：GitHub `coreelec-21-cpm` 快进合并 `4c50828c45 → 85be878af0`（R227–R236 共 10 个提交、101 文件、+5258/−642）；构建前 Gitee 停在 `1b0f2e36fa`（落后）。
2. 编译前全量 aarch64 ASan 全家桶复测第 1 轮：15 项命令全部通过，仅 4 条未构建镜像的预期 FAIL（`release-notes 内容`、`升级包缺失`、`固件包缺失`、`镜像 os-release 版本`），证据 `cache/incremental-beta91-20261224/retest-round1.log`。
3. 按 `docs/wb-followup-R236.md` §二清理 Kodi 旧解压目录 `build.DuneHD-Amlogic-ng.arm-21/build/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1`、`image/.stamps/kodi`、`.stamps/kodi`，使 `AVAHI_DAEMON=no→yes` 后 Kodi 按 `ENABLE_AVAHI=ON` / `HAS_ZEROCONF` 重新配置编译，不复用旧 `kodi.bin`。
4. 构建侧问题与处置：
   - 首次 release 在 `kodi-addon-tinyppi` 下载 2.13.0 源码时因 `ghfast.top` 代理 404 中断；改从官方 `codeload.github.com` 下载 `1cf129fa` 归档，SHA256 `aa8dc61da686f1f6da91f6ec00228c661ef31f541a9f3db783c50f57aa685196` 与 `package.mk` 一致后缓存入 `sources/kodi-addon-tinyppi/`（未改仓库包定义）。
   - 预缓存 avahi 0.8（阿里云镜像，`060309d7a333d38d951bc27598c677af1796934dbd98e1024e7ad8de798fedda`）与 nss-mdns 0.15.1（官方 codeload，`2d1b8de2e9ed5526f51c8bb627b719c07668465b5315787e7cfeed776ab90b9a`），均通过 SHA256 校验。
5. 完整 release 编译：`CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release`，耗时约 **17m42s**，退出码 0；`scripts/image mkimage` 耗时约 **1m36s**，退出码 0。日志 `cache/incremental-beta91-20261224/release.log`、`mkimage.log`。

## 二、编译后门禁与两轮全量复测

| 门禁 | 编译后结果 | 第 2 轮全量复测 |
|---|---|---|
| `scripts/lint.sh -v`（含 aarch64 交叉 ASan+UBSan 8 组、Python/Shell/C/XML/kdk） | PASS | FAIL=0 SKIP=0 |
| `scripts/asan-aarch64.sh` | PASS | EXIT=0 |
| `scripts/audit-extra-scope.sh` | PASS | FAIL=0 SKIP=0（6/6） |
| `scripts/verify-kdk --strict` | PASS | errors=0 warnings=0 |
| `skin_audit.py` / `verify-skin-clean.py` / `skin_button_contract.py` | PASS | 全 PASS |
| `scripts/check-r219-dtb.py --selftest` | PASS | PASS（dtc 1.4.5 / 1.7.0） |
| `scripts/smoke-test-dune` | **PASS=460 FAIL=0 SKIP=29** | **PASS=460 FAIL=0 SKIP=29** |
| `scripts/ci-local.sh` | **11/11 PASS FAIL=0 SKIP=0** | **11/11 PASS FAIL=0 SKIP=0** |
| `tools/emby-r146/compile_check_all.sh` | PASS | **43/43 通过**（21 补丁，fresh 源码 + 真实交叉 flags） |
| `tools/emby-r146/compile_check_dvl5.sh` | PASS | 2/2 通过 |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS | PASS=68 FAIL=0 |
| `tools/fastvfs-harness/build_and_run.sh` | PASS | PASS=42 FAIL=0 |
| `tools/emby-r146/run_tests.sh` | PASS | PASS=99 FAIL=0 |

> SKIP=29 为无真机/外部依赖的既有构建机合理跳过项；R227–R236 全部静态/mock/镜像级判据 `[PASS]`。两轮全量复测证据见 `cache/incremental-beta91-20261224/retest-round1.log`、`retest-round2.log`。

## 三、安装树核对（按 `docs/wb-followup-R236.md` §三）

安装树路径：`build.DuneHD-Amlogic-ng.arm-21/image/system`

| 核对项 | 结果 |
|---|---|
| `test -x usr/sbin/avahi-daemon` | PASS |
| `test -f etc/avahi/avahi-daemon.conf` | PASS |
| `test -f usr/share/services/avahi.conf` | PASS |
| `multi-user.target.wants/avahi-daemon.service` 软链 | PASS（→ `../avahi-daemon.service`） |
| `usr/lib/libnss_mdns*.so.2` | PASS（6 个） |
| `kodi.bin` 含 `_xbmc-jsonrpc-h._tcp` Zeroconf 发布串 | PASS |
| `script.tinyppi/addon.xml` 版本 `2.13.0` | PASS（且无旧 2.7.6 文件残留） |
| `skin.bluray` `2.0.0~rc169`、`script.dune-control` `1.0.15` | PASS |
| `usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.2"` | PASS |
| `etc/os-release` 含 `1.0.1R1beta91`；`etc/release-notes` 含 `dune-selftest v6.2`、`dune-features 1.0.10` | PASS |

## 四、产物 SHA256 与站点发布

| 文件 | SHA256 |
|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta91.tar` | `c8f7fc94807dac3a4231fa013bb501d180ac1d498cf08e2d611236e6bc7179e2` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta91-Generic.img.gz` | `ed493f474c1874cbd2559573b48b4ae9ec704f9609a7c9037780317f1c5ff254` |
| `usr/lib/kodi/kodi.bin` | `8a87519d7f4097fba43a1f18fd400e2f5e4d6fa5106c494614afd5c0ca8dc494` |
| `3rdparty/bootloader/dtb.img` | `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553` |
| 站点 `dune-selftest.txt`（v6.2） | `ce24fd8d6ec3fbfd9745338e1a447f0ce3479a8d5360bee80b8f40a84fa3c4b2` |

站点已同步：`/workspace/firmware-site/index.html`（版本、下载链接与 SHA256、自检 v6.2、beta91 更新日志段）、`log-paths.html`、`DuneHD-真机回归矩阵.md`（新增第 25 条）、`dune-selftest.txt`（v6.2）、双包与 `.sha256`；对外更新日志 `/workspace/DuneHD-ProVision4K-更新日志.md` 已更新 beta91 段落（用户视角、去 AI 味、不写编译测试内容），beta82 归档。旧 beta82 双包已从站点移除，保留 beta63 回滚备查。

## 五、问题总结与修复结果

本轮（R227–R236）共闭环 6 大类 22 项问题，逐项的现象/日志证据、根因、修复与验证结果见 `docs/fix/R227-R236_issue_summary_and_fixes.md`。核心用户可见修复：

- **发现链路**：恢复 `AVAHI_DAEMON="yes"`，Kodi 重编 Zeroconf，手机 DuneRemote 出厂默认即可 mDNS 扫描到 4Pro（R236）。
- **截屏与关机**：补丁 114 整屏清屏再抓、补丁 115/116 修正 Powerdown/Reboot 退出顺序与 XBPython finalize 崩溃（R230）。
- **影片根页**：补丁 117/119 点击回退、空「已观看 / %」消失、33 个默认图标补齐（R231/R233）。
- **TinyPPI**：升级 2.13.0、物理清理 2.7.6、8099 `.dune_web_default_v2` 迁移、监控页开箱可用（R229/R235）。
- **日志与界面**：播放记忆/向导空参/evrepeat/libinput/sources.xml/JSONRPC 枚举等噪声收口，插件信息页与设置页裁切修复（R228/R232）。
- **自检**：v5.4→v6.2，集成 beta82 六项验收只读证据（20i）、8099/TinyPPI 回归（20j-6/20m）、4Pro DTB/Avahi/Zeroconf/9090 核验（20n），修正 decoder timeout 配置行误报（R227/R230/R232/R233/R235/R236）。

## 六、未闭环项（待真机 / App 侧）

1. beta91 真机验收六类全部待执行：系统与服务（avahi active / 20n）、DuneRemote v1.3.12 扫描与遥控、TinyPPI 2.13.0/8099 监控页、Emby/播放、原厂蓝牙遥控/关机/WOL、日志与残留；清单见 `docs/wb-followup-R236.md` §四，站点回归矩阵第 25 条同步。
2. `CAMLCodec::GetPicture decoder timeout` 与本地 USB/SMB ISO 直读仍按 beta82 六项验收表抽测（本版未改播放链路）。
3. 9090 默认仅监听 `127.0.0.1`，DuneRemote 自动回退 HTTP 轮询；如需 WebSocket 实时推送需在 Kodi 设置手动开启（无认证，默认不放开）。
4. DuneRemote v1.3.12 APK 按红线不在本仓库处理；Android 17 `ACCESS_LOCAL_NETWORK` 权限弹窗与扫描需真机确认。
