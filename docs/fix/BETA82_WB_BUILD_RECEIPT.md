# BETA82 WB 构建回执（R222–R225）

- 版本：`1.0.1R1beta82`（皮肤 `2.0.0~rc167`，`dune-control 1.0.15`，`dune-features 1.0.1`，`dune-selftest v5.3`）
- 基线：`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`
- 构建日期：2026-12-23
- 合并来源：GitHub `4f0e4060ec` → `ff24d8a329`（R222–R225 共 5 提交；开发侧已清理 `docs/fix/logs/`、`docs/site/`、`Plan/`、`docs/plan-*.md`）
- 构建命令：
  ```sh
  runuser -u builder -- sh -c "cd '$PWD' && env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release"
  runuser -u builder -- sh -c "cd '$PWD' && env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image mkimage"
  ```

## 一、清理清单（增量编译）

保留 `sources/`（3.0G）与其余 230+ 包 stamp；仅清受影响 4 包 stamp + 解压树，避免补丁 113 删除源文件与 CMake 条目后残留 `BlurayIsoCache.cpp.o` 引用：

| 包 | 原因 |
|---|---|
| `kodi` | R222 补丁 113 删除 `BlurayIsoCache.cpp/.h` 与 CMake 条目，必须干净重编 |
| `kodi-theme-bluray` | R223 皮肤 `2.0.0~rc166` → `2.0.0~rc167` |
| `dune-features` | R224 `1.0.0` → `1.0.1`，新增 `legacy-addons-stale-cleanup` |
| `dune-control` | R222 删除死函数与未引用字符串（`1.0.15` 版本不变，源码更新） |

`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/` 与 addon 用户目录清理脚本由 `scripts/image release` 每次 `cp -PR --remove-destination` 覆盖安装树。清理与证据缓存清单：`cache/incremental-beta82-20261223/cleanup-manifest.txt`。

## 二、补丁与编译检查

- 11 个核心补丁按 `101.50 → 102 → 105 → 106 → 107 → 108 → 109 → 110 → 111 → 112 → 113` 顺序 `patch -p1 --fuzz=0 --batch` 应用，零 `.rej/.orig`；另应用 `103/104/dovi` 合计 14 补丁进入构建树。
- `tools/emby-r146/compile_check_all.sh`：**35/35 通过**（真实交叉 flags，较 beta81 的 34/34 增 1 个改动源文件）。
- `tools/emby-r146/compile_check_dvl5.sh`：**2/2 通过**。
- `release` rc=0（14m41s，236.08MB 文件系统）；`mkimage` rc=0（58s）。
- 构建树 Kodi 源码无 `.rej/.orig`。

## 三、门禁与冒烟

| 门禁 | 结果 |
|---|---|
| `scripts/ci-local.sh` | **11/11 PASS，FAIL=0 SKIP=0**（lint / aipq-bench / skin-audit / asan-aarch64 / fastvfs-harness / fastvfs-builtin / emby-r146-tests / compile-check-all / compile-check-dvl5 / smoke / ant） |
| `scripts/lint.sh -v` | FAIL=0 SKIP=0（aarch64 ASan、cppcheck/clang-tidy、Python/sh/XML/Ant 全家桶） |
| `scripts/smoke-test-dune` | **PASS=449 FAIL=0 SKIP=29**（beta81 为 444，+5 为 R222/R223/R224/R225 门禁） |
| `scripts/verify-kdk --strict` | errors=0 warnings=0 PASS |
| `scripts/audit-extra-scope.sh` | **6/6 PASS，FAIL=0 SKIP=0** |
| `verify-kodi-bin.py` ABI | `PersistSettings=0x12833b8 size=2576`，`D2=0x12862d0 size=1328`，PASS |
| `R222 / R223 / R224 / R225` 冒烟判据 | 全部 `[PASS]` |

**本轮额外修复 1 处门禁缺陷**：`scripts/audit-extra-scope.sh` 的 `audit_dtb()` 在构建机 dtc 1.7.0 下报 `R219 DTB 属性缺失: ['HHI 窗口 0xfe000000', 'clock-names']`——R225 声称已兼容 dtc 版本差异，但实际两处正则仍有边界错误：① `clock-names` 正则在 `"clk_uart"` 后多写闭引号，无法匹配 dtc 1.7.0 的 `"clk_uart\0clk_gate"` 同引号字符串列表；② `reg` 正则写死 `0x0` 而 dtc 1.7.0 输出 `0x00`。已改为 `r'clock-names\s*=\s*"clk_uart(?:\\0|"\s*,\s*")clk_gate"'` 与 `r'reg\s*=\s*<0x0+ 0xfe000000 0x0+ 0x4a0>'`，兼容 dtc 1.4.5 与 1.7.0，复测 6/6 PASS。

## 四、产物与安装树核对

| 产物 | SHA-256 |
|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta82.tar`（258M） | `b8034d982583552a8fb0d2687d16ca1b77f5fa3b2cf0da2e5dd2f7ad473fef02` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta82-Generic.img.gz`（236M） | `c819c391fddd8fa7caa4d8fbdc26b414ff68a62da5c44fb6077c11e333437f08` |
| `kodi.bin` | `22030fb174b210e3f0e9b58ec2079b82bf695e05d97388621bf165dca60bc73f` |
| `dtb.img`（沿用 R219 未变） | `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553` |

安装树核对：
- `os-release` `VERSION="1.0.1R1beta82"`；`release-notes` 首行 beta82。
- `dune-control 1.0.15`、`skin.bluray 2.0.0~rc167`、`plugin.video.filteredmovies 1.6.7`、`dune-selftest v5.3`。
- `/usr/lib/coreelec/legacy-addons-stale-cleanup`（5597B）与 `filteredmovies-stale-cleanup`（4984B）均 0755 可执行。
- `/usr/share/kodi/addons/` 下无 `plugin.video.emby`、`plugin.video.emby.vfs`、`vfs.stream.fast`、`script.dune-settings`、`script.dune-features`。
- `kodi.bin` 字符串：`CBlurayIsoCache::`=0、`enable Bluray ISO cache`=0、`skip Bluray ISO cache`=0；`ISO direct stream mode without separate ISO cache`=1、`ISO direct-range mode active`=1、`FastVFS eligible URL bypasses Kodi CFileCache`=1；`nm -DC` 无 `IsFastVFS` / `GetInnerFile` / `CBlurayIsoCache` 符号。

## 五、发布与文档

- 站点 `/workspace/firmware-site/`：`index.html`、`log-paths.html`、`DuneHD-真机回归矩阵.md`（24 条）升级到 beta82；下载区双包 SHA 更新；新增「beta82 六项真机验收表」章节与 `BETA82_六项真机验收表.md` 独立可下载表；beta82 双包与自检脚本 v5.3 已就位。
- 更新日志 `/workspace/DuneHD-ProVision4K-更新日志.md`：新增 beta82 段落（用户视角、去 AI 味），beta75 归档为历史版本，版本口径与对应关系同步。
- 六项真机验收表：`docs/fix/BETA82_六项真机验收表.md` 与站点同份，六项均标注「待真机执行」，含前置条件、操作步骤、证据抓取命令、通过判据与实测记录栏。
- 旧包与日志/文档清理见本轮回执第六节。

## 六、清理记录

- `target/` 与 `firmware-site/` 下 beta82 之前的所有旧刷机包（`.img.gz`）、升级包（`.tar`）、`.kernel`/`.system`、`.sha256` 已清理；仅保留当前 beta82 与站点静态页/自检脚本/验收表。
- `/workspace/` 顶层历史一次性报告、`.log`、`.bak-*`、旧 `.sha256` 与旧皮肤 zip 已清理；`/workspace/cache/` 与仓库 `cache/` 历史日志目录已清理，仅保留本轮 `cache/incremental-beta82-20261223/` 证据。
- 保留：源码仓库、`sources/`、`.codebuddy`、当前更新日志、当前站点、有效回执/交接单/修复文档。

## 七、当前其他问题与遗留项

1. **beta76–beta82 真机验收尚未执行**：构建侧仅完成静态门禁、编译与离线冒烟，不预先宣称真机生效；六项真机验收表待真机逐项填写。
2. `CAMLCodec::GetPicture decoder timeout`（此前 `elf:[6866ms]`）需 R215 + R222 单层缓存后在真机复测确认；若仍复现，附 `dmesg`、`kodi.log`、`kodi.old.log` 与操作时序转解码 / 显示链路定位，不再归因 VFS 缓存。
3. 本地 USB / SMB ISO 在 `CBlurayIsoCache` 物理删除后走直读流式读取，需抽测确认可播；若卡顿，单独评估是否仅用 Kodi 原生 `CFileCache` 而不恢复第二套 ISO 页缓存。
4. R219 DTB 六项属性生效后需回归 HDMI / HDR / DV / 音频，异常按 `docs/wb-followup-R219.md` 回退。
5. `android-super.py features` 首次导出 1.2GB / 240s 上限、AC3 转码设置项根因待真机日志确认。
6. 已知无害噪声（T9015 DAPM、TDM、film grain、ion、USB port2、DHD/Pcie、systemd）由 `dune-selftest v5.3` 归类保留。
7. DuneRemote APK 按红线未处理，由用户按既有流程自行发布 GitHub Release。
