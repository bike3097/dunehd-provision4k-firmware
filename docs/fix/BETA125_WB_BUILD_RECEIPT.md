# BETA125 WB 专属处理回执（R291：bxy007/CoreELEC X10.6.1 兼容移植与不兼容隔离 + 增量编译发布）

> 版本：`1.0.1R1beta125`（分支 `coreelec-21-cpm`；远端基线 `3cbaad9c6a`，WB 主提交 HEAD `bb135be483` / 修正提交见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2027-01-01
> 对应交接：`docs/fix/R291_x1061_compat_port.md`、`docs/fix/BETA124_WB_BUILD_RECEIPT.md`、`bxy007-X10.6.1_vs_beta124_差异对比.md`（工作区根目录）

## 一、本轮范围（R291，相对 beta124）

按用户确认的「移植兼容改进到 beta124」方向，从 `bxy007/CoreELEC` @ `e9978f29`（Release `X10.6.1`，2026-12-14）及其关联子仓库中，**仅移植经零 fuzz 与真实交叉编译验证、且与 DuneHD 定制层无冲突的 3 项改进**：

| # | 改动 | 来源 | 验证 |
|---|---|---|---|
| 1 | `CoreELEC-settings` 基线 `53345322…` → `5628110ccb65846ac82350920096b09bd6f5b2ad`（`bxy007/service.coreelec.settings`，7 个增量提交）：仅启用时检查更新、非 ASCII 更新通道与设置/更新 I/O 加固、手动发布目录只用配置 feed、取消超时 D-Bus 调用、蓝牙电量与 Samba 立即生效 | X10.6.1 第 5 条 | `0001-open-configuration-window-direct-module.patch` 零 fuzz；9 个 post_patch 脚本全部兼容（R26 两处 WARN 系上游已合入对应 guard 与 `if update_json:`，非回归） |
| 2 | 第 36 个 Kodi 补丁 `kodi-137-r291-bluray-refresh-title.patch`：蓝光直接 `SetState` 后刷新活动标题信息 | `bxy007/xbmc` `0f1208f` | 权威基线 + 35 补丁后零 fuzz，真实交叉编译通过 |
| 3 | 第 37 个 Kodi 补丁 `kodi-138-r291-stereo-gui-thread.patch`：立体声设置变更延迟到 GUI 线程 | `bxy007/xbmc` `758307c` | 同上 |

**不兼容隔离（未移植，逐项 dry-run 实证）**：

| 上游提交 | 失败 hunk | 隔离原因 |
|---|---|---|
| `8c0131d` / `1f24156` / `67fb857` / `f71c440` / `dacc989` | 29 / 17 / 52 / 14 / 6 | MVC 网络 ISO 与 FileCache 网络预读，与 FastVFS / ISO 流 / R249 缓存补丁大面积冲突（合计 112+ 处），会破坏原生 Emby 与 ISO 播放 |
| `2c2249a` | 70 | Kodi 22 实时启动同步与流打开中止，与 R251/R282 退出链路冲突 |
| `bce454a` / `e4a5737` | 2 / 7 | 与 R121/R122 双轨 ISO 补丁冲突 |
| 内核 54 提交、`media_modules-aml` 4 提交 | — | 涉及 R251/R261 IRQ 亲和性、103 overlay 与 DHD 驱动，高风险 |
| TinyPPI 换基线、皮肤、dovi5 机制、`dhdpci.ko`、`kodi.bin` | — | beta124 为 DuneHD 定制版，A 侧 `fc325e7c`/`skin.avdvplus.estuary`/4.4MB `dhdpci.ko`/不自带 dovi5 blob 均不兼容 |

**已具备无需移植**：`libbluray-68`（DV EL 注册恢复）beta124 已逐字节包含；`filecache.memorysize` 默认 256 MiB 与 beta124 行为一致；`connman-07` 在 1.44 已内含，`connman-06` 为上游防护 revert 不采纳；内核 `fb3ddc33…`、Kodi `e0614d7a…`、20 个通用 Kodi 补丁与 41 个同名 libbluray 补丁两侧基线一致。

## 二、重要口径

- **不可混刷**：两侧 `kodi.bin`、`dhdpci.ko`、`libudfread.so.3.0.0`、皮肤、systemd unit 与 dovi5 机制均不互换；本轮只做源码级兼容移植，不替换二进制。
- **定制层完整保留**：`skin.bluray` 2.0.0~rc175、DV/VS10/FEL、AI PQ、音频透传、SSH、103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko`、`dune-selftest v6.12`、R290/R289/R288/R287/R285/R284/R283、R282/R281/R280/R277/R279 均不变。
- **真机验收未执行**：代理未刷机，所有真机项均待用户按第七节与回归矩阵第 49 条回填，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

1. `tools/emby-r146/compile_check_all.sh`：权威 Kodi 基线零 fuzz 应用 **37 个内置补丁** + 真实交叉编译全部通过（`rc=0`）。
2. `CoreELEC-settings` 5628110 兼容性预检：`0001` 补丁 + 9 个 `post_patch` 脚本逐项验证；R26 两处 WARN 已核对上游源码（含 `[Aurora4Pro]` 兼容逻辑与 `if update_json:`），非回归。
3. 构建前全量门禁：`GATES FAILS=0`，`smoke PASS=502 FAIL=0 SKIP=33`、`harness 68/0`、`lint 0/0`、`verify-kdk 0/0`、皮肤三项、`ci-local 11/0/0`、`audit-extra 0/0`、DTB 自检通过、`.orig/.rej` 0 项。
4. 构建：`runuser -u builder` 执行 `scripts/image release` 与 `scripts/image mkimage`，均 `rc=0`。

## 四、构建后门禁（WB 真实执行）

| 门禁 | 结果 |
|---|---|
| `verify_image.py` beta125 镜像必检 | **80/80 PASS**（`=== 结果: ALL PASS`）；覆盖 R291 三项落地、37 补丁、`kodi.bin` 新哈希、settings 5628110、R283–R290 / R282 / R281 / R280 / R277+R278+R279 防回归、103 overlay `dhdpci.ko`、dovi5、音频透传、DTB/Image.lzo、tar 内 `SYSTEM` 与镜像一致性 |
| `run_gates.sh` 全量门禁 | **GATES FAILS=0**：`compile_check`（37 补丁零 fuzz + 真实交叉编译）、`py_compile`、`menu_test`、`host_tests`、`harness 68/0`、`smoke 510/0/29`、`lint 0/0`、`verify-kdk 0/0`、`verify-skin-clean`、`skin-button 78 checks`、`skin-audit`、`ci-local`、`audit-extra`（dtb-consistency / aarch64-asan）、`dtb-selftest`、`git-diff-check`、`.orig/.rej` 0 项 |

关键二进制指纹（与 beta124 对照）：

| 文件 | beta125 | 说明 |
|---|---|---|
| `kodi.bin` | `f0ed42c2c55ff1d704996d489d6b7a250673534f450f910a165422d22b44661a`（29,535,504 B） | 因 R291 两项补丁真实变化；beta124 为 `ccc93c4a…`，镜像与 tar 内 `SYSTEM` 一致 |
| `dhdpci.ko` | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`（3,009,968 B） | 103 overlay 唯一路径、版本串 `103.20.56.42`，与 beta124 逐字节一致 |
| `dtb.img` / `Image.lzo` | `6dd0e3a0…` / `bfd1bc46…` | 与 beta124 逐字节一致 |
| `dune-selftest.sh` | `d46501544f3cd262e7df598bda998e6df9a860906dbdc98e6df44b64667d6472` | v6.12，与 beta123 起一致 |

构建后门禁首轮 `smoke` 出现 1 项失败：R264 死代码/路径清理门禁命中本回执第 5 行引用的构建机工作区绝对路径；改为工作区根目录相对表述后复跑 `smoke PASS=510 FAIL=0 SKIP=29`，全量门禁 `GATES FAILS=0`。

## 五、发布产物与站点上线回填

| 产物 | 大小（字节） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta125.tar` | 274,360,320 | `0187ed0b40ddc5d7522282ffba7400315f346938c8311d01cb4e4fd140ef4c6d` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta125-Generic.img.gz` | 250,593,384 | `870bb58b6b3b11f99cb4bff38b0ee2d6d216671d2b6180a545d26f4773414477` |

站点与对外文档（HTTP 服务 `127.0.0.1:3000` 实测）：

- 发布页 `index.html` 与 `DuneHD-ProVision4K-更新日志.md` 切到 beta125，新增用户视角章节「beta125：设置更新检查更稳、蓝光定位与 3D 切换顺滑」；beta124 标记为历史版本，beta113 仍为稳定回退版，beta112 仍为撤回状态。
- `DuneHD-真机回归矩阵.md` 新增第 49 条（R291 兼容移植与累计验收，勾选框待真机回填）；`log-paths.html` 同步版本口径；`dune-selftest.txt` 为 v6.12（SHA256 `d4650154…`）。
- beta125 双包及各自 `.sha256`、页面与自检脚本均 HTTP 200；beta124 旧包（`.tar` / `-Generic.img.gz` 与 `.sha256`）已撤下并返回 404；页面旧 SHA 命中 0 次。
- 发布脚本首次执行时 `selftest` SHA 常量抄漏 18 位触发断言，已修正为完整 64 位 SHA 后发布成功；站点落盘 SHA 与构建产物一致。

推送记录：主提交 `bb135be483`（10 文件，+1064/-52）与回执 HEAD 修正提交均已推送 GitHub / Gitee 的 `coreelec-21-cpm` 分支，最终双端 HEAD 一致、工作树干净。

## 六、当前遇到的问题与后续如何处理

1. **R291 兼容边界**：X10.6.1 的 3D MVC 网络预读与内核增量与 DuneHD 定制层不兼容，本轮已隔离。若后续确需引入，需先重构 FastVFS/ISO 流与 DHD 103 overlay，不能整包替换。
2. **R282/R288/R281/R279 累计真机项**：beta124 真机验收仍未执行，beta125 刷机后按回归矩阵第 49 条一并复验。
3. **settings 升级观察点**：留意 `post_patch` 日志中 R26 的两处 `[WARN]` 仅为已合入项；若出现其他 WARN 需即时排查。

## 七、真机验收清单（刷入 beta125 后逐项回填）

1. 系统 → CoreELEC：关闭自动检查时不联网查更新；中文等非 ASCII 更新通道下设置菜单不卡顿、不空白；断网超时请求及时取消。
2. 「关于」点击打开、主页「网络」一键落到网络页正常。
3. 直接定位/跳转蓝光原盘片段后标题信息同步刷新；快速切换 3D / 立体声设置无异常且保存生效。
4. 播放 UHD ISO（15044）≥8 秒后重启 Kodi，确认 4–8 秒 `Deactivated successfully` 干净退出、无 `stop-sigterm timed out`/`SIGKILL`（R282/R288 累计项）。
5. `systemctl --failed` 0 项；`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` `FAIL=0 WARN=0`；R281 失败单元清零；R279 虚拟环绕动态项复验。
6. 确认本机仍为 `skin.bluray`、103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko`，未出现 X10.6.1 组件混入。

---
