# BETA110 WB 专属处理回执（beta109 启动重启修复 + 非标蓝光 ISO 修复 + 代码审计与真机问题反馈）

> 版本：`1.0.1R1beta110`（分支 `coreelec-21-cpm`，合并 HEAD `fcef09551d`）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-27
> 对应交接单：`docs/wb-followup-R265.md`、`docs/fix/R265_beta109_bootloop.md`、`docs/fix/R265_checks_push_log.md`、`docs/fix/R265_device_log_20261227.md`、`docs/fix/R266_log_fix_20261227.md`
> 上游交接：`docs/fix/R263_code_audit.md`、`docs/fix/R264_cleanup_audit.md`

## 一、本轮范围（R265 + R266 累计，相对 beta109）

| 轮次 | 范围 | 核心内容 |
|---|---|---|
| R265 / beta110 | 修复 beta109 启动约 9s 无限重启 / 回退安卓 | 新增 `001-R265-disable-dhd-fw-coredump-bugon.patch`（ap6xxx-aml PCIe 构建过滤 `-DDHD_FW_COREDUMP`，消除 `DUMP_MEMFILE_BUGON` 触发的内核 `BUG_ON(1)`）；`boot-trace.sh` 增加 `/sys/fs/pstore` 与 `/var/lib/systemd/pstore` 早抓取；`dune-selftest v6.9` 改用 `modinfo -F version` 判定 R261 DHD overlay，并修正 R262 续播按钮 XML 注释误报 |
| R266 / beta110 | 修复无 `BDMV/index.bdmv` 的非标蓝光 ISO 误判 DVD | 新增 `kodi-134-r266-bluray-iso-without-index.patch`（index 缺失且存在 `BDMV/PLAYLIST/*.mpls` 时交 libbluray 按 PLAYLIST 起播；连 mpls 都没有时取最大 `BDMV/STREAM/*.m2ts` 走 `CDVDInputStreamFile`）；`libudfread-01`/`libbluray-69` 大小写不敏感回退补丁 |

## 二、重要口径（延续 beta103 / beta107 / beta109）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级），设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；DTB `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）不变。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 c952e407 与 4.9.269 同树构建，版本串 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`。
- 截屏定案不变：仅输出干净 GL GUI/字幕覆盖层+黑底（不含影片画面），不恢复 amvideocap/GE2D 视频层回退。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta110-build-20261227/`（`release.log`、`mkimage.log` 及 11 项门禁日志）。
- `scripts/image release`：exit 0（13m46s）；`scripts/image mkimage`：exit 0（1m14s）。
- 深哈希变化自动触发 `ap6xxx-aml`、`kodi`、`libudfread`、`libbluray`、`dune-features` 干净解包重编：
  - R265 补丁在 `bcmdhd.101.10.591.x/Makefile` 第 473–477 行命中 `filter-out -DDHD_FW_COREDUMP`；新 `dhdpci.ko` 不含 `scheduling mem dump`、`Force BUG_ON`、`BUG_ON for pcie link down` 三类字符串（均计 0），版本串仍为 `101.10.591.33.20`，未回退 103 预编译。
  - Kodi 134 补丁命中 `DVDFactoryInputStream.cpp`（含 `HasBlurayPlaylist`/`FindLargestBlurayM2ts`/`BDMV/index.bdmv missing, using BDMV/PLAYLIST layout`）；`libudfread` 与 `libbluray` 内嵌 `udfread.c` 均含 `_ascii_name_ieq` 大小写回退。
  - `/etc/os-release` `VERSION="1.0.1R1beta110"`、`/etc/release-notes` 首行为 beta110；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.9"`；`boot-trace.sh` 含 3 处 `capture_pstore`/`pstore-`。
  - tar 内 `SYSTEM.md5`、`KERNEL.md5` 全量 `md5sum -c` 均 rc=0；901 模块、无未知符号。

## 四、代码审计与 WB 侧最小修复（重要）

WB 侧独立审计 R265/R266 源码与门禁，发现并修复 1 项上游补丁与真实构建基线不一致的问题：

1. **补丁 `kodi-134-r266-bluray-iso-without-index.patch` 首次编译失败**：上游 R266 基于未经本仓库前置补丁修改的上游干净源码生成，Hunk #1 上下文含 `filesystem/File.h`、`video/VideoFileItemClassify.h`、`using namespace KODI;`，而本仓库经 `kodi-102-native-emby` 等前置补丁改写后 include 区块为 `filesystem/CurlFile.h`；且补丁引用了本仓库 Kodi 21 源码中**不存在的 `XFILE::CUDFContext::Get(image)` 与 `filesystem/UDFContext.h`**，Hunk #2 还引用了**未定义的 `fileFlags`**。上游 `compile_check_all.sh` 补丁清单停在 133、未纳入 134，故 dry-run 漏检。
2. **最小修复**：以权威 Kodi 基线 tar + 全部 32 个前置补丁建立真实基线，用 Kodi 21 真实存在的 `XFILE::CDirectory::GetDirectory(url, items, XFILE::CDirectory::CHints())` + `CFileItemList`（全局命名空间）+ `StringUtils::EndsWithNoCase` 重写 UDF 目录扫描辅助函数，m2ts 兜底改用真实 flags `XFILE::READ_TRUNCATED | XFILE::READ_BITRATE | XFILE::READ_CHUNKED`；补丁零 fuzz 应用，并经**真实 aarch64 交叉编译命令单独编译 `DVDFactoryInputStream.cpp.o` 通过（rc=0，92192 B）**。
3. **门禁补强**：将 `P_R266` 纳入 `tools/emby-r146/compile_check_all.sh`（补丁存在性、零 fuzz 应用、`--patch` 编译检查），后续新增补丁不再漏检。
4. 其余审计：新补丁格式正常、`git diff --check` 0、文档/源码无构建机绝对路径残留。

## 五、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=489 FAIL=0 SKIP=29（含 R265/R266 断言） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `skin_button_contract.py` | PASS / PASS |
| `kodi-theme-bluray/verify/skin_audit.py` | 全部通过（focus 203 失败 0） |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0（含 Ant） |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |

## 六、发布产物与站点上线回填（2026-12-27）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta110.tar` | 274,626,560 | `699f6ed831bc14235c1d5a27ff7e46a64821be211be9a4f7fdd0bfacc5af27f8` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta110-Generic.img.gz` | 250,793,757 | `9313dacd406bea20b1705a4be52ce7c28bfe42c06dd4a9b471afa4f8d10c7dad` |
| 镜像内 `dhdpci.ko`（101.10.591.33.20 同树） | 4,401,968 | `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae` |
| `dune-selftest.sh` / `dune-selftest.txt`（v6.9） | 200,183 | `1550e78c32091af9083c7bc0fcee4452f28f20b6324fe274b012666ea948a927` |
| `kodi.bin` | — | `0b1e1a920e4029a8abc552b092cf8c5b9281592e610825ca6e3587ca7ae74e56` |
| `Image.lzo`（不变） | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、更新日志、真机回归矩阵（新增第 36 条）、`log-paths.html` 同步 beta110 / v6.9；beta109 旧包撤下（404）。
- 线上校验：发布页、日志路径页、回归矩阵、自检脚本与 beta110 双包 HTTP 200，beta109 旧包 404。

## 七、当前遇到的问题与后续如何处理（真机反馈）

### 7.1 真机已反馈的问题（来源：`docs/fix/R265_device_log_20261227.md`、`docs/fix/R266_log_fix_20261227.md`）

| # | 问题 | 性质与现状 | 后续处理 |
|---|---|---|---|
| 1 | beta109 升级后约 9s 无限重启 / 回退安卓 | 根因：101 源码 `dhdpci.ko` 默认 `-DDHD_FW_COREDUMP` 将 PCIe/FW 挂死变成 `BUG_ON(1)` 内核 panic | R265 已过滤该宏，beta110 新 `dhdpci.ko` 已剔除 BUG_ON 字符串；**需真机刷 beta110 验证进桌面、无硬复位** |
| 2 | hotfix1 离线恢复包 SSH 密码登录失败 | 普通用户重打包导致 `/usr/cache/shadow` 权限 0000 读不到、成 0 字节 | hotfix2 已用 pseudo 恢复 11994 条路径 uid/gid/mode 修正；**仅过渡救砖用，最终以 beta110 为准** |
| 3 | hotfix2 下 272 行 `disagrees about version of symbol` + 1 次 `__local_bh_enable_ip` WARNING + 自检 4 项 FAIL | 103 预编译模块回退的已知过渡态副作用；其中 R262 续播按钮 FAIL 为 v6.8 子串 grep 命中 XML 注释的误报 | beta110 换同树 101 模块 + v6.9 版本判定与精确 XML 匹配；**真机复测符号不匹配=0、WARNING: CPU=0、自检 FAIL=0** |
| 4 | WiFi 连接与 IPv4 获取未完成 | hotfix2 驱动已就绪（`Firmware up`/`wlan0` 注册/扫描），但新 `/storage` 未连 AP；**用户已改用有线网络观看，WiFi 不再作为本轮验收项** | R265 源码修复保留不删除；若后续需 WiFi，单独复测连接与 DHCP，并给 `wifi-selfheal.log` 早期时间基线降噪 |
| 5 | Emby 15045《堕落2：死点 (2026)》73.9GB `.bluray.iso` 播放失败报 `VIDEO_TS.IFO failed` | 非标 ISO 无 `BDMV/index.bdmv`，Kodi 工厂误走 DVD(dvdnav) 分支 | R266 补丁 134 已重建并真实编译通过；**真机复测应出现 `BDMV/index.bdmv missing, using BDMV/PLAYLIST layout` + `CDVDInputStreamBluray::OpenStream`，或仅 m2ts 时 `falling back to largest BDMV/STREAM m2ts`，且不再出现 `VIDEO_TS.IFO failed`** |
| 6 | `wifi-selfheal.log` 早期未识别 `Firmware up`、Emby 首次 DNS/网关错乱 33s 后自愈、停播瞬间 `Kodi is not playing any file` 竞态 | 非致命噪声，不影响播放与系统 | 已记录，后续版本可单独降噪；本轮不扩大改动范围 |

### 7.2 后续处理路径

1. **真机刷入 beta110（优先 OTA / Recovery，无法进系统则用 hotfix2 恢复后再升）**，按第七节验收清单与回归矩阵第 36 条逐项回填。
2. **若再次异常重启**：确认 `/flash/boot-trace/pstore-<boot#>/` 是否生成 `console-ramoops`/`dmesg-ramoops`（R265 新增 panic 现场早抓取），连同 `/flash/boot-trace/` 回传，无需串口。
3. **0 警告闭环判据**：`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` = 0、`dune-selftest v6.9` `FAIL=0`、进桌面无硬复位。
4. **非标蓝光 ISO 复测**：播放 Emby 15045，对照复测 15088《速度与激情8》标准蓝光 ISO 与一部 DVD ISO 确认无退化。
5. **回滚**：如 beta110 异常，可回滚并恢复 `DUNE_RELEASE_TAG="1.0.1R1beta109"` 或先用 hotfix2 救砖；`/storage/.kodi/userdata`、`/storage/.config/dune-settings` 不清理、不迁移。
6. 本轮只做固件；真机验收未执行，上述 #1–#6 与回归矩阵第 36 条须由真机回填后方可结项。

## 八、真机验收清单（刷入 beta110 后逐项回填）

1. 版本与自检：确认 `1.0.1R1beta110`、自检 `dune-selftest v6.9`；`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`，20s 全 PASS（含 R261 DHD 版本判定、R262 续播按钮精确判定）。
2. 启动稳定性：升级后进 CoreELEC 桌面，无约 9s 反复硬复位、无首次升级回退安卓；`/flash/boot-trace/boot-N.log` 出现 `MILESTONE M1/M2/M3`。
3. DHD 归零（有线网络下亦核对）：`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` = 0、`BUG_ON` = 0；`modinfo /usr/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` 版本 `101.10.591.33.20`、vermagic 4.9.269；`strings` 无 `scheduling mem dump`/`Force BUG_ON`。
4. 非标蓝光 ISO：播放 Emby 15045《堕落2：死点 (2026)》应正常起播且日志出现 `BDMV/index.bdmv missing, using BDMV/PLAYLIST layout` + `CDVDInputStreamBluray::OpenStream`（或仅 m2ts 时 `falling back to largest BDMV/STREAM m2ts`），无 `VIDEO_TS.IFO failed`；对照 15088 标准蓝光 ISO 与一部 DVD ISO 无退化。
5. 回归矩阵第 36、35、34、33、32 条全项通过；`systemctl --failed` 为空。
6. 异常回传：`dune-logs-v6.9-*.tar.gz`、`dmesg`、`kodi.log`、`/flash/boot-trace/`（含 `pstore-*` 若有）、问题截图。
