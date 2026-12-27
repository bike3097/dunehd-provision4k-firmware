# BETA111 WB 专属处理回执（R266 独立审计收尾 + WiFi 专项复核 + 增量编译发布）

> 版本：`1.0.1R1beta111`（分支 `coreelec-21-cpm`，合并 HEAD `306ac7b1cf`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-28
> 对应交接：`docs/fix/R266_beta110_audit.md`、`docs/fix/BETA110_WB_BUILD_RECEIPT.md`、`docs/wb-followup-R265.md`

## 一、本轮范围（R267，相对 beta110）

拉取远端最新 2 个提交（`1d8c3b6a99 audit(r266)`、`306ac7b1cf fix(wifi)`），两处源码修复均注明「需下次 WB 构建才进入镜像」，故按仓库惯例升版 `1.0.1R1beta111` 做增量编译并发布：

| 项 | 内容 |
|---|---|
| R266 补丁 134 收尾 | 清理 `kodi-134-r266-bluray-iso-without-index.patch` 头部重复的 `---`/`+++`；标准 DVD ISO 探测由 `XFILE::CDirectory::GetDirectory()` 改为 Kodi 21.3 已有的 `XFILE::CUDFDirectory::GetDirectory()`（UDF 内部静默返回 false），消除标准 DVD ISO 播放时的两条 ERROR 噪声，不改变蓝光 ISO 起播逻辑 |
| WiFi 专项复核 | `wifi-power-cycle.py` 复位等待设备重新枚举超时由打印 WARN 仍返回 0 改为返回 3（与文件头退出码说明一致）；`wifi-selfheal.sh` 三处日志降噪/纠偏（`allow_delay_fwdl=NA` 注明参数权限为 0 不可读不代表失败、`ip link up` 后接口已注册无需失败样式日志）；**未改动任何 WiFi 驱动/固件/NVRAM/国家码/DPC/L1SS/ASPM 行为** |
| 门禁补强 | `compile_check_all.sh` 增「`+++` 后紧跟重复 `---` 头」检查；`smoke-test-dune` 新增 P134 直读 `CUDFDirectory` 与补丁头无重复断言；README / 门禁文案补丁计数由「三十二」同步为「三十三」 |
| 版本同步 | `options` 的 `DUNE_RELEASE_TAG` 升为 `1.0.1R1beta111`；新增 `release-notes-1.0.1R1beta111`（含 R267 段落）；`smoke-test-dune` 31 处当前版本断言同步为 beta111；README 当前版本与回执指向更新 |

## 二、重要口径（延续 beta103 / beta107 / beta109 / beta110）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级）；设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；DTB 仍为 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）未变。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 c952e407 与 4.9.269 同树构建，版本串 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`，SHA256 与 beta110 完全一致；三类危险字符串（`scheduling mem dump` / `Force BUG_ON` / `BUG_ON for pcie link down`）均为 0。
- 截屏定案不变：仅输出干净 GL GUI/字幕覆盖层+黑底（不含影片画面），不恢复 amvideocap/GE2D 视频层回退。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta111-build-20261228/`（`release.log`、`mkimage.log` 及 11 项门禁日志）。
- `scripts/image release`：exit 0（12m45s）；`scripts/image mkimage`：exit 0（58s）。
- 镜像内核对：
  - `/etc/os-release` `VERSION="1.0.1R1beta111"`、`/etc/release-notes` 首行为 beta111；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.9"`。
  - `kodi.bin` 含 `BDMV/index.bdmv missing, using BDMV/PLAYLIST layout` 与 `falling back to largest BDMV/STREAM m2ts`，并含 `CUDFDirectory` 引用（标准 DVD 探测降噪进入镜像）。
  - `wifi-power-cycle.py` 含 `return 3`；`wifi-selfheal.sh` 含 `allow_delay_fwdl=NA` 注明与 `ip link set` 日志纠偏。
  - tar 内 `target/SYSTEM.md5`、`target/KERNEL.md5` 全量 `md5sum -c` 均 rc=0。
  - `dhdpci.ko` SHA256 `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`，与 beta110 同树模块一致。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=490 FAIL=0 SKIP=29（含 P134 UDF 直读与补丁头无重复断言） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过（focus 203 失败 0） |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0（含 Ant） |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2026-12-28）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta111.tar` | 274,636,800 | `cc49af62ed852807e3e3ca67a84e66b7aa9bc600877c1ed8a26c87c02638e0e1` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta111-Generic.img.gz` | 250,794,393 | `d8534353404654f5168501a86dcb06f89e280079444c32c6adec9008bbab922a` |
| 镜像内 `dhdpci.ko`（101.10.591.33.20 同树，不变） | 4,401,968 | `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae` |
| 镜像内 `kodi.bin`（含 CUDFDirectory 探测降噪） | — | `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4` |
| `dune-selftest.sh` / `dune-selftest.txt`（v6.9，不变） | 200,183 | `1550e78c32091af9083c7bc0fcee4452f28f20b6324fe274b012666ea948a927` |
| `Image.lzo`（不变） | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |
| `dtb.img` / 单板 DTB（不变） | 87,972 | `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、更新日志、真机回归矩阵（新增第 37 条）、`log-paths.html` 同步 beta111 / v6.9；beta110 旧包撤下（404）。
- 线上校验：发布页、日志路径页、回归矩阵、自检脚本与 beta111 双包 HTTP 200，beta110 旧包 HTTP 404。

## 六、当前遇到的问题与后续如何处理（延续 beta110 真机反馈）

beta110 回执第七节 #1–#6 与回归矩阵第 36 条仍待真机回填；本轮 beta111 未新增真机问题，仅收敛 beta110 的 DVD 探测日志噪声与 WiFi 脚本返回码/日志表述。

1. **真机优先**：如尚未刷入 beta110，可直接刷 beta111（覆盖 R265/R266/R267 全部修复）；如已刷 beta110 且运行正常，可按需 OTA 至 beta111 获取 DVD 探测降噪与 WiFi 脚本修正。
2. **验收清单**：按 beta110 回执第八节与回归矩阵第 36、37 条逐项回填；重点确认进桌面无约 9s 硬复位/回退安卓、`dmesg` 符号不匹配=0、`WARNING: CPU`/`__local_bh_enable_ip`/`BUG_ON`=0、`dune-selftest v6.9 FAIL=0`、Emby 15045 无 index 蓝光 ISO 正常起播、标准 DVD ISO 无多余 BDMV 探测 ERROR。
3. **异常回传**：`dune-logs-v6.9-*.tar.gz`、`dmesg`、`kodi.log`、`/flash/boot-trace/`（含 `pstore-*` 若有）、问题截图。
4. **回滚**：如 beta111 异常，可回滚并恢复 `DUNE_RELEASE_TAG="1.0.1R1beta110"`；`/storage/.kodi/userdata`、`/storage/.config/dune-settings` 不清理、不迁移。
5. 本轮只做固件；真机验收未执行，上述项与回归矩阵第 36、37 条须由真机回填后方可结项。

## 七、真机验收清单（刷入 beta111 后逐项回填）

1. 版本与自检：确认 `1.0.1R1beta111`、自检 `dune-selftest v6.9`；`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`，20s 全 PASS。
2. 启动稳定性：升级后进 CoreELEC 桌面，无约 9s 反复硬复位、无首次升级回退安卓；`/flash/boot-trace/boot-N.log` 出现 `MILESTONE M1/M2/M3`。
3. DHD 归零（有线网络下亦核对）：`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` / `BUG_ON` = 0；`modinfo /usr/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` 版本 `101.10.591.33.20`、vermagic 4.9.269。
4. 非标蓝光 ISO：播放 Emby 15045《堕落2：死点 (2026)》应正常起播且日志出现 `BDMV/index.bdmv missing, using BDMV/PLAYLIST layout` + `CDVDInputStreamBluray::OpenStream`（或仅 m2ts 时 `falling back to largest BDMV/STREAM m2ts`），无 `VIDEO_TS.IFO failed`；对照 15088 标准蓝光 ISO 与一部 DVD ISO（DVD 应无多余 BDMV 探测 ERROR）。
5. 回归矩阵第 37、36、35、34、33 条全项通过；`systemctl --failed` 为空。
6. 异常回传：`dune-logs-v6.9-*.tar.gz`、`dmesg`、`kodi.log`、`/flash/boot-trace/`（含 `pstore-*` 若有）、问题截图。
