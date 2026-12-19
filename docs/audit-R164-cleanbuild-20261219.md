# R164 beta68 clean build 执行回执（2026-12-19）

分支：`coreelec-21-cpm`
基线：`ca346784b4`（R164 修复提交）→ 本轮新增 `10b961d9d6`
目标：`1.0.1R1beta68`

---

## 一、同步与基线

- 远端 GitHub `ca346784b4` 含两笔 R164 提交（8b64ff4818 文档口径、ca346784b4 beta67 死机修复），本地 ff 合并到位。
- Gitee（origin）仍停在 `004171e9e8`，落后两笔；本轮结束前按授权同步。
- 本地/GitHub HEAD 一致：`ca346784b4`（修复提交前）。

## 二、P0-01 门禁（本机，构建机工具齐全）

| 项 | 结果 | 证据 |
|---|---|---|
| `scripts/lint.sh -v` | **FAIL=0 SKIP=0** | `docs/fix/logs/R164/lint.log`（含 aarch64 ASan 8 组、pyflakes/flake8/pylint/black/mypy、shellcheck、cppcheck、clang-tidy、kdk errors=0） |
| `scripts/smoke-test-dune` | **PASS=399 FAIL=0 SKIP=29** | `docs/fix/logs/R164/smoke.log`；SKIP=29 为无镜像构建树的镜像级项。34i R164 七项全 PASS |
| 编译后复跑 smoke | **PASS=399 FAIL=0 SKIP=29** | `/workspace/cache/r164-evidence/smoke-final.log` |
| 编译后复跑 lint | **FAIL=0 SKIP=0** | `/workspace/cache/r164-evidence/lint-final.log` |
| `compile_check_all.sh` | **16/16** | `/workspace/cache/r164-evidence/compile-check-all.log` |
| `compile_check_dvl5.sh` | **2/2** | `/workspace/cache/r164-evidence/compile-check-dvl5.log` |
| `run_tests.sh`（Emby） | **PASS=54 FAIL=0** | `/workspace/cache/r164-evidence/emby-tests.log` |
| `build_and_run.sh`（FastVFS） | **PASS=36 FAIL=0** | `/workspace/cache/r164-evidence/fastvfs.log` |
| `verify-kodi-bin.py --self-test` | PASS | good PASS / alias FAIL / no-return FAIL |
| beta67 缺陷产物 ABI 门禁 | 正确 FAIL（RC=1） | 备份 `kodi-beta67-defective.bin` MD5 `70d6080f470193527b26588b9f2519db`，门禁检出 6 组零长度别名 + PersistSettings 同址 + 析构无返回 |

## 三、本轮新发现并修复的真实 Bug（构建机 clean build 才暴露）

**现象**：首次 clean build 在 `[092/327]` 处 `JsonSchemaBuilder:host` 报
`Not possible to detect toolchain automatically. Add PKG_TOOLCHAIN= to package.mk` 中止（RC=1）。

**根因链**（已用插桩确证）：
1. R164 在 `kodi/package.mk` 的 `configure_package()` 里新增 `echo "[R164] Kodi: disable LTO + IPA-ICF ..."`（第 50 行）。
2. `config/functions` 的 `source_package` 在 late variable binding 阶段通过 `pkg_call_exists_opt configure_package` **实际执行**该函数；其 stdout 被 `$(get_pkg_version kodi)` 命令替换捕获。
3. `PKG_VERSION` 被污染为 `[R164] Kodi: disable LTO + IPA-ICF (...)\ne0614d7a...`，进而 `get_build_dir kodi` 返回 `build/kodi-<日志文本>-e0614...` 的错误路径。
4. `JsonSchemaBuilder` 的 `PKG_CMAKE_SCRIPT="$(get_build_dir kodi)/tools/depends/native/JsonSchemaBuilder/src/CMakeLists.txt"` 指向不存在的路径 → 自动检测失败。
5. beta66/beta67 增量编译未触发 kodi 首次重解包，该副作用一直被掩盖；clean build 首次重解包 kodi 才暴露。

**验证证据**：插桩打印 `PKG_CMAKE_SCRIPT=[.../kodi-[R164] Kodi: disable LTO + IPA-ICF (...) e0614d7a.../...] exists=no`。

**修复**：`echo ... >&2`——日志标记走 stderr（仍进构建日志，满足 P0-02 标记要求），不再污染 stdout 命令替换。提交 `10b961d9d6`。

**修复后验证**：
- `get_pkg_version kodi` = `e0614d7a6713369bbcfe42152223f1cdaec3dbf1`（干净）
- `get_build_dir kodi` = `.../build/kodi-e0614d7a...`（正确）
- `scripts/build JsonSchemaBuilder:host` 单独构建 RC=0

## 三-B、本轮新发现并修复的第二个 Bug（禁 LTO 后 Kodi 链接失败）

**现象**：echo 修复后重编推进到 `[321/327]` 时 `kodi:target` 链接失败：
`undefined reference to void BitstreamIoWriter::write_n<unsigned long long>(...)`（来自 `DoViRpuWriter.cpp`）。

**根因**：`BitstreamIoWriter.cpp` 的 `write_n<T>` 模板定义在 .cpp，末尾只有 `uint8_t/uint16_t/uint32_t` 三个显式实例化；
`DoViRpuWriter.cpp` 调用了 `write_n<uint64_t>`。beta66/67 开启 LTO 时链接器跨 TU 内联/实例化掩盖了缺失；
R164 禁用 LTO 后（`-fno-lto -fno-ipa-icf`）暴露为链接错误。属上游 xbmc e0614 基线自带缺陷，非本地补丁引入。

**修复**：新增 `kodi-104-fix-dovi-rpu-writen-uint64.patch`，补 `template void BitstreamIoWriter::write_n<uint64_t>(uint64_t, uint32_t);`。
补丁零 fuzz `git apply --check` 通过，由构建系统按序自动应用。提交 `d87a7fb6ce`。

## 四、clean build 执行

- 清理：kodi build 目录 / `.stamps/kodi` / `install_pkg/kodi-e0614*` / sysroot 与 image 内 `kodi.bin`（清理后 kodi.bin 计数 4→0）。
- 命令：`runuser -u builder -- env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release`
- 原始日志：`/workspace/cache/r164-evidence/r164-release.log`。
- 轮次：
  1. 首轮 `[092/327]` JsonSchemaBuilder 失败 → echo 污染 bug（已修）。
  2. 二轮 `[321/327]` kodi 链接失败 → write_n<uint64_t> 缺失（已修）。
  3. 三轮：应用 kodi-104 补丁后重编 → **327/327 DONE、0 FAILED、release RC=0**（耗时 13m27s）。
- mkimage：**RC=0**（54s）。
- 产物：`target/Dune-HD-Pro-Vision-4K_1.0.1R1beta68.tar`（270540800 字节）、
  `...-Generic.img.gz`（247107721 字节），自带 .sha256 与实测一致。

## 五、产物级验证（beta68 交付物）

| 项 | 结果 | 证据 |
|---|---|---|
| release 全量编译 | **327/327 DONE、0 FAILED、RC=0** | r164-release.log |
| 构建日志 ABI 门禁 | **PASS**：`PersistSettings=0x1285818 size=2576, D2=0x1288730 size=1328` | r164-release.log |
| 产物内 os-release | `VERSION="1.0.1R1beta68"` | SYSTEM unsquashfs |
| 产物内 release-notes | beta68 首行正确 | SYSTEM unsquashfs |
| **产物内 kodi.bin ABI 门禁** | **PASS**（RC=0，FAIL 行 0） | verify-kodi-bin.py 对 SYSTEM 内 kodi.bin |
| readelf 符号复核 | PersistSettings size=2576 @0x1285818；D1/D2 size=1328 @0x1288730（不同址，无错折叠） | readelf -sW |
| 产物 kodi.bin MD5 | `2e20f44df3f546620e79e16a3c423450`（29289452 字节），与缺陷版 `70d6080f...` 不同 | md5sum |
| tar SHA256 | `977ced785bde29056a0dded0d5057558cd6b57c575d0e48244a7464d83e1b082` | sha256sum -c OK |
| img.gz SHA256 | `ac89a851917b89536e1a79381bd84a407023a5707655ca5fb377a3508c197ba8` | sha256sum -c OK |

## 六、站点上线与回读

- `dune-selftest.txt` 同步 v5.0，SHA `859fe9985b04a465edc5c40b2d7c8e1af68e2177ee797537725dbca3128e7533`。
- build.py 版本/下载链接/SHA 全部切 beta68；更新日志写入 beta68 段落（去 AI 味，无编译测试词）并标注 beta67 已撤下。
- 回归矩阵新增第 16 条 R164 验收（15→16 条）。
- 重新生成 index.html / log-paths.html；线上回读：index 显示 beta68、beta68 tar/img.gz HTTP 200、content-length 与本地一致。
- **线上流式 SHA256 回读一致**：tar `977ced78...`、selftest `859fe998...` 与本地完全相同。
- beta67：index.html 下载入口已撤下（0 个链接），警示公告已加；物理文件仍保留在站点目录（直链可访问，符合历史版本保留惯例，是否彻底删除待用户定夺）。

## 七、待办（需授权 / 用户侧）

- [ ] commit `10b961d9d6`、`d87a7fb6ce` 及本回执文档推送 GitHub（需授权）
- [ ] Gitee 同步（需授权；文档注明"按实际授权另行执行"）
- [ ] beta67 物理文件是否从站点彻底删除（需授权）
- [ ] 真机 T1–T10 验收（需用户真机，构建机无法覆盖）
- [ ] 已刷 beta67 设备按应急方案升级/回滚（用户侧）
