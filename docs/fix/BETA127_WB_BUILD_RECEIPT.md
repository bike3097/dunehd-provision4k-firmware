# BETA127 WB 专属处理回执（R293：全量代码审计修复、vsurround C/脚本去重、lint 全覆盖与 compile_check 补 R291 + 增量编译发布）

> 版本：`1.0.1R1beta127`（分支 `coreelec-21-cpm`；远端基线 `8916a60d1e`，WB 主提交 `ab0ba5e403` / 修正提交见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2027-01-01
> 对应交接：`docs/wb-followup-R293.md`、`docs/fix/R293_code_audit.md`、`docs/fix/R293_checks_push_log.md`、`docs/fix/BETA126_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R293，相对 beta126）

并入远端 R293 审计修复提交 `ece08b747e` 与检查日志回填 `8916a60d1e`，并在 beta126 基线上打包。**本轮为源码审计与门禁补洞，不新增/修改 Kodi 补丁（仍为 38 个，R292 为最新一个），不改变 beta126 已发布行为。**

| # | 改动 | 说明 | 验证 |
|---|---|---|---|
| 1 | `alsa-plugins-vsurround/src/{pcm_vsurround.c,vsurround_core.c,vsurround_core.h}` | 修复 cppcheck/clang-tidy 告警：准确 `sizeof(*p)`/`sizeof(*map)` 分配、失败路径显式释放、`memcpy` 改逐项赋值、`copy_config_path()` 有界复制并拒绝超长截断、删除未使用 `vsurround_reset()` 并以 C11 聚合零初始化；ALSA callback ABI 保留 | `lint.sh` cppcheck/clang-tidy `FAIL=0 SKIP=0`，host ASan+UBSan 全 PASS |
| 2 | `alsa-plugins-vsurround/tests/` | 插件/加载/效果测试全部纳入 ASan+UBSan，新增 `VSURROUND_SAMPLE` 样本配置复制回归；`test_plugin_load.c` 缓冲区改 `void *` | `run_host_tests.sh` core/plugin/load/effect/control 全 PASS |
| 3 | `packages/addons/script/dune-features/scripts/vsurround-ctl.sh` | 新增 `VSURROUND_SAMPLE` 覆盖、`write_default_conf()`（从 `preset_values standard` 派生默认配置）、`params_equal()` 统一数值容差比较、`enable_vsurround()`/`disable_vsurround()` 启停收口；接口与状态语义不变 | shellcheck / bash -n / dash -n 全通过，R293 smoke 门禁通过 |
| 4 | `scripts/lint-scope.txt`、`scripts/lint.sh` | 新增 `c-plugin:` 段，将 vsurround 2 个源文件与 4 个 host 测试纳入 `cppcheck`、`clang-tidy` 与 host ASan+UBSan；`cppcheck` 启用 `--inline-suppr` | `lint.sh -v` `FAIL=0 SKIP=0` |
| 5 | `tools/emby-r146/compile_check_all.sh` | 补齐 `--patch "$P_R291_A" --patch "$P_R291_B"` 与 38 补丁文案，覆盖 `DVDInputStreamBluray.cpp` 与 `StereoscopicsManager.cpp`；同步 `smoke-test-dune` 与 `test_volume_curve.py` 断言 | WB 构建机实跑 `rc=0`，R291 两 cpp 真实交叉编译 OK |
| 6 | `tools/filteredmovies-r198`、`tools/filteredmovies-r199` | mock lambda 未使用参数改 `_ms`/`_wid`，清理 vulture 100% 告警 | `vulture --min-confidence 100` 0 告警 |

## 二、重要口径

- **定制层完整保留**：`skin.bluray` 2.0.0~rc175、DV/VS10/FEL、AI PQ、音频透传、SSH、103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko`、`dune-selftest v6.12`，以及 R292/R291/R290/R289/R288/R287/R285/R284/R283/R282/R281/R280/R277/R279 均不变；X10.6.1 不兼容项继续隔离，不混刷。
- **二进制范围**：按交接单仅重编 `alsa-plugins-vsurround`（仍为 32-bit ARM ELF 共享库）与 `dune-features`；Kodi 补丁无变更，`kodi.bin` 与 beta126 逐字节一致，默认 stock 音频链路不变。
- **真机验收未执行**：代理未刷机，所有真机项均待用户按第六节与回归矩阵第 51 条回填，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

1. 拉取双端最新：Gitee 为 `7a5b7bef82`，GitHub 追加 R293 `ece08b747e` 与 `8916a60d1e`，已 fast-forward 并入。
2. WB 构建机 `tools/emby-r146/compile_check_all.sh`：权威 Kodi 基线零 fuzz 应用 **38 个内置补丁** + 真实交叉编译全部通过（`rc=0`），`DVDInputStreamBluray.cpp` 与 `StereoscopicsManager.cpp` 均纳入编译覆盖并 OK。
3. 构建前全量门禁：`GATES FAILS=0`（`smoke PASS=504 FAIL=0 SKIP=33`、`harness 68/0`、`lint 0/0 SKIP=0`、`verify-kdk 0/0`、皮肤三项、`ci-local 0/0`、`audit-extra 0/0`、DTB 自检通过、`.orig/.rej` 0 项）。
4. 构建：清理 `alsa-plugins-vsurround` 与 `dune-features` 的 `build_target` stamp 后，`runuser -u builder` 执行 `scripts/image release` 与 `scripts/image mkimage`，均 `rc=0`；确认两个包均 CLEAN→BUILD→INSTALL 重编，未重编 `kodi.bin`。

## 四、构建后门禁（WB 真实执行）

| 门禁 | 结果 |
|---|---|
| `verify_image.py` beta127 镜像必检 | **83/83 PASS**（`=== 结果: ALL PASS`）；覆盖 R293 `vsurround-ctl.sh` 与 `libasound_module_pcm_vsurround.so` 重编（32-bit ARM ELF 校验）、`kodi.bin` 与 beta126 逐字节一致、38 补丁、R292 皮肤与 `pvr.iptvsimple` 隐藏迁移定义保留、R291 三项落地、R283–R290 / R282 / R281 / R280 / R277+R278+R279 防回归、103 overlay `dhdpci.ko`、dovi5、音频透传、DTB/Image.lzo、tar 内 `SYSTEM` 与镜像一致性 |
| `run_gates.sh` 全量门禁 | **GATES FAILS=0**：`compile_check`（38 补丁零 fuzz + 真实交叉编译，含 R291 两 cpp）、`py_compile`、`menu_test`、`host_tests`、`harness 68/0`、`smoke 512/0/29`、`lint 0/0 SKIP=0`、`verify-kdk 0/0`、`verify-skin-clean`、`skin-button 78 checks`、`skin-audit`、`ci-local 0/0`、`audit-extra 0/0`、`dtb-selftest`、`.orig/.rej` 0 项 |

关键二进制与资源指纹（与 beta126 对照）：

| 文件 | beta127 | 说明 |
|---|---|---|
| `kodi.bin` | `d4b1a1abaa2f9ce739e01e7aeebe7dcfe7ff9306eb592c165bef40068ea6cadf`（29,535,504 B） | R293 未改 38 个 Kodi 补丁，与 beta126 逐字节一致；镜像与 tar 内 `SYSTEM` 一致 |
| `usr/lib/coreelec/vsurround-ctl.sh` | `8881559670d53275d97607d1e75976da11fa66c682c80556c814bc4e5882a145` | R293 去重收口重编（beta126 为 `8b6b438b…`），含 `VSURROUND_SAMPLE` / `write_default_conf()` / `params_equal()` / `enable_vsurround()` / `disable_vsurround()`，保持可执行 |
| `usr/lib/alsa/libasound_module_pcm_vsurround.so` | `6044e63deb490acfa29116bab59d1019978759614006ac1b7586c95239ae8c3c`（13,988 B） | R293 C 审计修复重编（beta126 为 `d9bd88a0…`），仍为 ELF 32-bit ARM EABI5 共享库 |
| `usr/config/vsurround.conf.sample` | `85924c6deca39bbbd73226b97cb86012dcb313e32b9fca0cc4e196bdc6c0bda8` | 未变；`AML-AUGESOUND.conf` 保持 stock（0 处 vsurround） |
| `skin.bluray/1080p/Settings.xml` | `c4aadc3dc91a6bf26c0df358d456b5d951d94087d268cf1e269889c7ac47873d` | R292 直开实例 1 动作保留，未变 |
| `dhdpci.ko` | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`（3,009,968 B） | 103 overlay 唯一路径、版本串 `103.20.56.42`，与 beta126 逐字节一致 |
| `dtb.img` / `Image.lzo` / `dune-selftest.sh` | `6dd0e3a0…` / `bfd1bc46…` / `d4650154…` | 与 beta126 逐字节一致，自检 v6.12 |

## 五、发布产物与站点上线回填

| 产物 | 大小（字节） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta127.tar` | 274,370,560 | `90d0c65907ddf664af0b3d281c25de2722ada3e11fe9ec0ccd42e315fe0beb38` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta127-Generic.img.gz` | 250,595,105 | `0b88aff486af1a07b5a6253b2a20a06f8804b12f96b92dec4ccad696d15afdc3` |

站点与对外文档（HTTP 服务 `127.0.0.1:3000` 实测）：

- 发布页 `index.html` 与 `DuneHD-ProVision4K-更新日志.md` 切到 beta127，新增用户视角章节「beta127：虚拟环绕内部实现收口，设置与播放照旧更稳」；beta126 标记为历史版本，beta113 仍为稳定回退版，beta112 仍为撤回状态。
- `DuneHD-真机回归矩阵.md` 新增第 51 条（R293 代码审计修复与累计验收，勾选框待真机回填）；`log-paths.html` 同步版本口径；`dune-selftest.txt` 为 v6.12（SHA256 `d4650154…`）。
- beta127 双包及各自 `.sha256`、页面与自检脚本均 HTTP 200；beta126 旧包（`.tar` / `-Generic.img.gz` 与 `.sha256`）已撤下并返回 404；页面旧 SHA 命中 0 次。

## 本轮排障

构建前门禁首轮 `lint` 4 项失败（并连锁导致 `ant` 与 `audit-extra` 失败）：WB 构建机 LLVM 18.1.3 的 `clang-tidy` 对 4 个 vsurround host 测试中常量格式串的 `fprintf(stderr, ...)` 报 `clang-analyzer-security.insecureAPI.DeprecatedOrUnsafeBufferHandling`，与远端开发机旧版工具链口径不同。修复方式：`scripts/lint.sh` 的 `c-plugin` clang-tidy 段仅对 `*/tests/*` 文件禁用该单个 analyzer 检查项，生产插件源文件仍保持全量 clang-tidy 检查；修复后 `lint FAIL=0 SKIP=0`、`ant`/`audit-extra` 全绿，构建前与构建后两次 `GATES FAILS=0`。

推送记录：主提交与回执 HEAD 修正提交均已推送 GitHub / Gitee 的 `coreelec-21-cpm` 分支，最终双端 HEAD 一致、工作树干净。

## 六、真机验收清单（刷入 beta127 后逐项回填）

1. 虚拟环绕菜单开关、light/standard/strong 预设、开启/关闭流程与状态提示正常，无新增异常日志；ALSA 插件仍为 32-bit ARM ELF 共享库，默认 stock 音频链路不变。
2. 设置 → 直播电视 → IPTV 源设置直达实例 1 真实配置，插件配置选择框无空「编辑插件设置」；IPTV 直播、EPG、回放左右键（R290）正常，R293 不改上述接口与状态输出。
3. `systemctl --failed` 0 项；`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` `FAIL=0 WARN=0`；确认本机仍为 `skin.bluray`、103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko`，复验回归矩阵第 50、49、48…33 条累计项。

---
