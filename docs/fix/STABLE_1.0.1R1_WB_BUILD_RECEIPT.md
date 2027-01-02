# STABLE 1.0.1R1 WB 专属处理回执（稳定版构建发布、门禁与真机验收回填）

> 版本：`1.0.1R1`（稳定版，分支 `coreelec-21-cpm`；源码基线 `007c034a62`，本次版本/回执提交见推送记录）
> 构建机：WB 本地增量编译（待 WB 回填日期、构建用户、耗时）
> 状态：**源码侧稳定版准备完成，待 WB 重编 `kodi.bin`、构建镜像、跑全量门禁并在真机复测后回填本回执**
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

## 四、WB 实测回执（待 WB 回填）

| 项目 | 实测结果（待填） |
|---|---|
| 源码 HEAD 与版本提交 | 待 WB 填（`coreelec-21-cpm` HEAD、`DUNE_RELEASE_TAG="1.0.1R1"`） |
| 构建时间 / 用户 / 日志 | 待 WB 填 |
| `compile_check_all.sh` | 待 WB 填：39 补丁零 fuzz + 真实交叉编译 rc=0，列出 `SMBWSDiscoveryListener.cpp`、`DVDInputStreamBluray.cpp`、`StereoscopicsManager.cpp` 结果 |
| `run_gates.sh` 全量门禁 | 待 WB 填：`GATES FAILS=0` 及 smoke/lint/kdk/harness/ci-local/audit-extra 分项数字 |
| `verify_image.py` | 待 WB 填：`X/X PASS` 与 R295/版本号断言结果 |
| `kodi.bin` 指纹 | 待 WB 填：大小与 SHA256（应与 beta127 的 `d4b1a1ab…` 不同，说明 R295 已编入） |
| `libasound_module_pcm_vsurround.so` / `vsurround-ctl.sh` | 待 WB 填：应与 beta127 一致（未改动） |
| `dhdpci.ko` / `dtb.img` / `Image.lzo` / `dune-selftest.sh` | 待 WB 填：应与 beta127 一致（未改动） |
| `Dune-HD-Pro-Vision-4K_1.0.1R1.tar` | 待 WB 填：大小、SHA256 |
| `Dune-HD-Pro-Vision-4K_1.0.1R1-Generic.img.gz` | 待 WB 填：大小、SHA256 |
| 站点与旧包处理 | 待 WB 填：首页/更新日志/HTTP 200/旧包 404 或历史状态 |

## 五、真机稳定版验收清单（待 WB/用户回填）

1. 刷入 `1.0.1R1` 后确认 `/etc/os-release` 为 `VERSION="1.0.1R1"`，Kodi「关于」/系统信息版本与 `release-notes` 首行一致；`cat /etc/release-notes | head -1` 含 `1.0.1R1`。
2. **R295 专测**：冷启动进入 Kodi 桌面后查 `/storage/.kodi/temp/kodi.log`，`grep -E '192\.168\.1\.15|3911|bad/illegal format|CURLE_URL'` 0 命中；文件源浏览 SMB 网络列表不出现打印机 `192.168.1.15`；局域网 Windows 主机（`pub:Computer`）仍能发现并进入共享。
3. **基础健康**：`systemctl --failed` 0 项；`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` 为 FAIL=0 WARN=0；确认 `skin.bluray`、103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko` 均保留。
4. **稳定版回归**：连续重启 3–5 次均进入主桌面；本地/Emby/蓝光 ISO 播放与退出正常；R261 长片 ±30 秒跳转正常；IPTV 数字键、回切、上下切台、左右音量正常；虚拟环绕菜单开关/预设与重启 Kodi 正常，无新增崩溃、花屏、卡死、SIGKILL。
5. **放行/回滚**：上述全部通过后才将 `1.0.1R1` 标为正式稳定版；若 R295 日志复现或出现播放/重启/IPTV 回归，不回退为稳定版，保留 beta127 并记录日志/复现步骤交给源码侧继续处理。App（DuneRemote）本轮不纳入真机验收。
