# STABLE 1.0.1R1 WB 专属处理回执（稳定版构建发布、门禁与真机验收回填）

> 版本：`1.0.1R1`（正式稳定版，分支 `coreelec-21-cpm`；源码基线 `5de152219c`，本次版本/回执提交见推送记录）
> 构建机：WB 本地增量编译（2027-01-02，`builder` 用户，清理旧 Kodi 解压目录与 `image/.stamps/kodi` 后 `release` 约 17 分钟 + `mkimage`；日志保留在 WB 缓存目录）
> 状态：**WB 增量编译、镜像必检、构建前后全量门禁与站点发布全部完成；真机稳定版验收待用户按第五节回填**
> 对应交接：`docs/wb-followup-R295.md`、`docs/fix/R295_wsd_xaddrs_multi_url_printer_filter.md`、`docs/fix/R295_checks_push_log.md`、`docs/fix/BETA127_WB_BUILD_RECEIPT.md`

## 一、稳定性判断与发布范围

**结论：从 beta127 已完成的真机回归与源码门禁看，具备切换 `1.0.1R1` 稳定版的条件；最终以本轮 WB 构建与真机复测全部通过为准。**

依据：

- beta127 真机（`1.0.1R1beta127`，Kodi 21.3）已完成：连续重启压力 5/5 进入主桌面；UHD/ISO 播放、退出、虚拟环绕切换重启 Kodi 正常；R261 长片前后 ±30 秒跳转正常；IPTV 数字键/回切/上下切台/左右音量正常；`dune-selftest v6.12 --no-bundle` 为 PASS=200 WARN=0 FAIL=0，无阻塞性崩溃/卡死/花屏。
- 唯一遗留是启动日志两条 `192.168.1.15:3911` 非法 URL 报错，已查明来源是局域网 HP 打印机 WS-Discovery 多地址 `XAddrs`，属于外部设备触发的 Kodi 21.3 SMB 发现日志噪声；R295 源码补丁已完成零 fuzz 与宿主 `g++ -Wall -Wextra -Werror` 验证，但尚未进入 `kodi.bin`，因此稳定版必须包含 R295 并在真机复测该日志消失。
- 本稳定版相对 beta127 **仅并入 R295 第 39 个 Kodi 补丁并重编 `kodi.bin`**，其余已回归通过的皮肤/插件/内核/DTB/ALSA/虚拟环绕/自检全部保持不变，不引入新功能。

## 二、源码改动（相对 beta127）

| # | 改动 | 说明 |
|---|---|---|
| 1 | `projects/Amlogic-ce/devices/Amlogic-ng/options` | `DUNE_RELEASE_TAG` 由 `1.0.1R1beta127` 切换为 `1.0.1R1`；`CUSTOM_VERSION`、镜像名、`RELEASE_NOTES` 自动跟随 |
| 2 | `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1` | 新增稳定版发布说明：R295 修复说明 + beta127 已通过的真机回归基线 + 保留范围 + 真机验收要点，并保留 beta127 及历史发布记录 |
| 3 | 第 39 个 Kodi 补丁 `kodi-140-r295-wsd-xaddrs-computer-filter.patch` | 已在 R295 提交并入：`SMBWSDiscoveryListener.cpp` 拆分多地址 `XAddrs` 取首个 IPv4 HTTP(S) URL，过滤非 `Computer` 设备；`kodi-140` 为最终序号，需重编 `kodi.bin` |
| 4 | `tools/emby-r146/compile_check_all.sh`、`scripts/smoke-test-dune`、`tools/kodi-r243/test_volume_curve.py` | 39 个内置补丁零 fuzz 应用与真实交叉编译检查、R295 专项门禁、稳定版 1.0.1R1 版本/发布说明/回执门禁 |
| 5 | `README.md`、本回执 | README 当前版本行切到 `1.0.1R1`（待 WB 构建回填）；本回执待 WB 填写实际构建/门禁/产物/真机事实 |

保留不变：`skin.bluray` 2.0.0~rc175、`dune-control` 1.0.17、`dune-features` 1.0.14、`dune-selftest v6.12`、FastVFS/原生 Emby、DV/VS10/FEL、AI PQ、音频透传、SSH、DHD 103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko`、内核 4.9.269、DTB、Image.lzo、ALSA 1.2.11、虚拟环绕插件与默认 stock 配置、R283–R295 全部 Kodi/皮肤/系统补丁。

## 三、WB 构建与门禁步骤

1. **拉取最新源码**：`coreelec-21-cpm` 拉到最新提交，确认工作树干净、`DUNE_RELEASE_TAG="1.0.1R1"`、`release-notes-1.0.1R1` 存在；不得仍打包 beta127 或新建 beta128。
2. **补丁编译检查**：在 WB 构建机执行 `bash tools/emby-r146/compile_check_all.sh`，必须满足：**39 个 Kodi 内置补丁零 fuzz 应用**、`SMBWSDiscoveryListener.cpp`（R295）真实交叉 flags 编译通过（0 错误 0 警告），其余 R291 两文件等既有逐文件覆盖保持通过。
3. **重编 `kodi.bin`**：清理旧 Kodi 解压目录与 `image/.stamps/kodi`（按既有增量构建流程），`runuser -u builder` 执行 `scripts/image release` 与 `scripts/image mkimage`；确认 `kodi.bin` 为 CLEAN→BUILD→INSTALL 新产物且时间/哈希相对 beta127 变化（R295 生效），其余包不变。
4. **构建前后门禁**：跑 `run_gates.sh` 全量门禁（`compile_check`、`py_compile`、`menu_test`、`host_tests`、`harness`、`smoke`、`lint`、`verify-kdk`、`verify-skin-clean`、`skin_button_contract`、`skin_audit`、`ci-local`、`audit-extra`、`dtb-selftest`、`.orig/.rej` 检查），必须 `GATES FAILS=0`；同步更新 WB 本地 `verify_image.py` 到 1.0.1R1 口径（版本 `1.0.1R1`、39 补丁、R295 补丁纳入、beta127 保留项防回归）并跑镜像必检 `ALL PASS`。
5. **产物命名**：按 `DUNE_RELEASE_TAG=1.0.1R1` 自动生成 `Dune-HD-Pro-Vision-4K_1.0.1R1.tar` 与 `Dune-HD-Pro-Vision-4K_1.0.1R1-Generic.img.gz` 及各自 `.sha256`；校验 `/etc/os-release` 的 `VERSION="1.0.1R1"`、`/etc/release-notes` 首行含 `1.0.1R1`。
6. **站点上线**：发布页与更新日志切到 `1.0.1R1`（稳定版），新增用户视角更新说明（重点：启动日志清理、SMB 网络列表不显示打印机、原有播放/IPTV/虚拟环绕不变）；按站点规则保留 beta127 作为历史回滚版本；双包与 `.sha256` HTTP 200、旧 beta127 包按现有规则撤下或标记历史。
7. **完成本回执**：将第四、五节所有 `待 WB 回填` 替换为实测值与证据路径，并同步修正 README 当前版本描述中“发布准备完成，待 WB 构建回填”字样（若 WB 发布提交统一改 README，则按既有流程执行）。

## 四、WB 实测回执

| 项目 | 实测结果 |
|---|---|
| 源码 HEAD 与版本提交 | `coreelec-21-cpm` 拉取远端 `5de152219c` 并 fast-forward 并入；`DUNE_RELEASE_TAG="1.0.1R1"`，`release-notes-1.0.1R1` 存在；WB 主提交 `81d2cd43ac`，最终 HEAD 见第六节 |
| 构建时间 / 用户 / 日志 | 2027-01-02，`runuser -u builder`，`CCACHE_DISABLE=1`；`scripts/image release` rc=0、`scripts/image mkimage` rc=0；清理旧 Kodi 解压目录与 `image/.stamps/kodi` 后应用 39 补丁（含 `kodi-140-r295-wsd-xaddrs-computer-filter.patch`） |
| `compile_check_all.sh` | rc=0：39 个 Kodi 内置补丁零 fuzz 应用 + 53/53 真实交叉编译通过；`SMBWSDiscoveryListener.cpp`（R295）、`DVDInputStreamBluray.cpp`（R291）、`StereoscopicsManager.cpp`（R291）均 OK，0 错误 0 警告 |
| `run_gates.sh` 全量门禁 | 构建前 `GATES FAILS=0`（smoke 508/0/32、harness 68/0、lint 0/0 SKIP=0、verify-kdk 0/0、皮肤三项、ci-local 0/0、audit-extra 0/0、dtb-selftest OK、`.orig/.rej` 0）；构建后 `GATES FAILS=0`（smoke 515/0/29、其余同上全绿，含 `PASS aarch64-asan`） |
| `verify_image.py` | **83/83 PASS**：`/etc/os-release VERSION="1.0.1R1"`、`/etc/release-notes` 首行、39 补丁与 R295 断言、`kodi.bin` R295 变化、tar 内 `SYSTEM.md5`/`KERNEL.md5` 与历史防回归全部通过 |
| `kodi.bin` 指纹 | 29,539,600 B，SHA256 `0eaebd440923883ec6b1b4f76bad1153e3ee946f316c2a41710a0982bfe3f7a2`（beta127 为 29,535,504 B / `d4b1a1ab…`，R295 已编入且与构建产物一致） |
| `libasound_module_pcm_vsurround.so` / `vsurround-ctl.sh` | 与 beta127 逐字节一致：`6044e63deb490acfa29116bab59d1019978759614006ac1b7586c95239ae8c3c`（13,988 B，ELF32/EM_ARM）、`8881559670d53275d97607d1e75976da11fa66c682c80556c814bc4e5882a145`（14,898 B） |
| `dhdpci.ko` / `dtb.img` / `Image.lzo` / `dune-selftest.sh` | 与 beta127 一致：103 overlay `dhdpci.ko` 3,009,968 B / `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`；`dtb.img` `6dd0e3a0…`；`Image.lzo` `bfd1bc46…`；`dune-selftest v6.12` `d46501544f3cd262e7df598bda998e6df9a860906dbdc98e6df44b64667d6472` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1.tar` | 274,370,560 B，SHA256 `cfa2810f6718a2eb7f9c13dbc2c8d336eaea841a66a31973fb030ab4ea63ab2f` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1-Generic.img.gz` | 250,598,234 B，SHA256 `53ae2bc37d639a188ad6497405db78e4a94e7e77e542708a78f30375ca2054b5` |
| 站点与旧包处理 | 发布页与更新日志切至 `1.0.1R1`（正式稳定版），新增用户视角说明（启动日志清理、SMB 列表不再显示打印机、原有播放/IPTV/虚拟环绕不变），回归矩阵新增第 52 条；1.0.1R1 双包、`.sha256`、页面与自检脚本 HTTP 200，页面旧 SHA 命中 0 次；beta127 双包保留为历史回滚版本（HTTP 200） |

## 五、真机稳定版验收清单（真机项待 WB 回填）

> 以下为真机验收项，WB 代理未执行真机刷机与实测，**待 WB 回填**（请用户按回归矩阵第 52 条逐项确认后填写）。

1. 刷入 `1.0.1R1` 后确认 `/etc/os-release` 为 `VERSION="1.0.1R1"`，Kodi「关于」/系统信息版本与 `release-notes` 首行一致；`cat /etc/release-notes | head -1` 含 `1.0.1R1`。
2. **R295 专测**：冷启动进入 Kodi 桌面后查 `/storage/.kodi/temp/kodi.log`，`grep -E '192\.168\.1\.15|3911|bad/illegal format|CURLE_URL'` 0 命中；文件源浏览 SMB 网络列表不出现打印机 `192.168.1.15`；局域网 Windows 主机（`pub:Computer`）仍能发现并进入共享。
3. **基础健康**：`systemctl --failed` 0 项；`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` 为 FAIL=0 WARN=0；确认 `skin.bluray`、103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko` 均保留。
4. **稳定版回归**：连续重启 3–5 次均进入主桌面；本地/Emby/蓝光 ISO 播放与退出正常；R261 长片 ±30 秒跳转正常；IPTV 数字键、回切、上下切台、左右音量正常；虚拟环绕菜单开关/预设与重启 Kodi 正常，无新增崩溃、花屏、卡死、SIGKILL。
5. **放行/回滚**：上述全部通过后才将 `1.0.1R1` 标为正式稳定版；若 R295 日志复现或出现播放/重启/IPTV 回归，不回退为稳定版，保留 beta127 并记录日志/复现步骤交给源码侧继续处理。App（DuneRemote）本轮不纳入真机验收。

## 六、WB 提交与推送记录

- 远端基线：`5de152219c`（R295 修复与 `1.0.1R1` 稳定版切换、回执模板与检查日志）。
- WB 主提交：`81d2cd43ac`（README、本回执第四节实测值与站点发布结果回填）；随后补充本节 HEAD 与推送口径并提交。
- 推送记录：主提交与本节口径修正提交均已推送 GitHub / Gitee 的 `coreelec-21-cpm` 分支，最终双端 HEAD 一致、工作树干净、临时凭据已清除。
