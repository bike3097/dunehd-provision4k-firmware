# beta93（1.0.1R1beta93）WB 构建、代码审计与发布回执

日期：2026-12-25
执行方：WB（本机沙箱 `/workspace/blu-ray-player-system-backup/CoreELEC-cpm`，builder 用户构建）
分支：`coreelec-21-cpm`（`dunehd-provision4k-firmware`）
对外版本：`1.0.1R1beta93`（`DUNE_RELEASE_TAG` 单点未改，未开 beta94）
镜像内组件口径：皮肤 `skin.bluray 2.0.0~rc171`、`script.dune-control 1.0.16`、`dune-features 1.0.11`、`dune-selftest v6.3`、TinyPPI `2.13.0`、`plugin.video.filteredmovies 1.6.7`（补丁 0001–0009），Kodi 内置补丁 24 个。

## 一、源码拉取与代码审计

- 拉取 GitHub 远端（官方 IP SSH）至 `6a5b718bc6`（R238–R244 共 13 个提交）；本地先前未推送的 beta92 回执提交经 rebase 保留在最新 HEAD 之上（`f8a33a887e`），仅 `README.md` 版本行与远端 beta93 描述冲突，采用远端 beta93 描述并完整保留 `BETA92_WB_BUILD_RECEIPT.md`。
- 委托独立代码审计专家对 R238–R244 全量改动（`99ac8ebea6..6a5b718bc6`）做只读审计：补丁 102/119/122/123、FilteredMovies 0009、`script.dune-control`、dune-features 脚本与 systemd 单元、皮肤 rc171 XML。审计专家实测 `test_audit_today.py`、`test_volume_curve.py`、`test_emby_switch.py` PASS，`test_p1.py` 15/15 PASS，`test_r199.py` 在 0001–0009 完整树 PASS，皮肤审计与 XML 解析全过。
- 审计结论：无阻断发布项；提出 2 项建议修复与 1 项观察。
- 按「系统化问题定位」流程移交修复工程师处理为 **R245**（并入 beta93，不开 beta94），详见 `docs/fix/R245_audit_fix.md`：
  1. **补丁 102 取消回调悬垂指针**：`Connect` 的 `XFERINFODATA` 指向调用方临时 `std::function`（`&cancelled` 绑定引用形参），`Connect()` 返回后对象析构、`m_handle` 残留该地址。核实 `CONNECT_ONLY` 后句柄仅走 `getinfo/send/recv/cleanup`、不再 `perform`，故在 `curl_easy_perform` 成功后立即将 `CURLOPT_XFERINFOFUNCTION` 与 `CURLOPT_XFERINFODATA` 清为 `NULL`（已确认编入 `kodi.bin` 构建源码 `EmbyClient.cpp:1141-1142`）。
  2. **关闭 Emby 后在途回写不复查开关**：`emby_writeback.py` 原只在 `sync_once` 开头查一次 `emby_disabled`。现改为 `_apply_pending` 每次 `api.apply` 前及 `sync_once` 调用前后复查开关，关闭即中止本轮并保留剩余 pending 与重试参数不清空。
  3. **补丁 123 音量曲线 NaN/Inf 兜底不对称**：`PercentToGain` 对非有限或 `<=0` 输入返回 `-60.0f`；`GainToPercent` 对 NaN/-Inf 返回 `0.0f`、+Inf 返回 `1.0f`；常规档位 0%/25%/50%/100% 不变（已确认编入构建源码 `AEUtil.h` `std::isfinite`）。
  4. **附带修复 HEAD 既有补丁 122 hunk 头偏移 1 行**：`CurlBuffer.cpp` 第 7 段头 `-3707` 改 `-3708`，消除 GNU patch 产生的 `.orig` 使 `compile_check_all.sh` 编译前误 FAIL 的问题；产物字节不变。

## 二、固件增量构建（两轮，最终包以第 2 轮含 R245 产物为准）

命令（builder 用户，CCACHE_DISABLE=1）：
`PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` → `... scripts/image mkimage`

| 轮次 | 结果 | 用时 | 说明 |
|---|---|---|---|
| 第 1 轮（R244 HEAD） | release exit=0，mkimage exit=0 | 约 17m35s | 24 补丁干净解包编译通过，验证基线可构建 |
| 第 2 轮（并入 R245 修复后最终发布轮） | release exit=0，mkimage exit=0 | 约 15m15s | 变更包 clean 重解包/重编重打（kodi、dune-control、skin、filteredmovies 等），本回执全部核对与站点产物均取自本轮 |

## 三、构建后全量门禁与静态核对（第 2 轮最终树实测）

| 门禁/核对项 | 实测结果 |
|---|---|
| `bash tools/emby-r146/compile_check_all.sh` | exit 0，真实 PASS（非 SKIP）：干净基线「二十四个内置补丁」零 fuzz 应用无 `.rej/.orig`，按构建树 `compile_commands.json`（1542 条）真实交叉 flags 编译 **45/45 通过** |
| `bash scripts/lint.sh -v`（构建后复跑） | exit 0，`FAIL=0 SKIP=0`（Python 51 文件、Shell、C、ASan/UBSan 本机与 aarch64 交叉 qemu、kdk 全 PASS） |
| `bash scripts/smoke-test-dune`（构建后镜像就绪） | exit 0，`PASS=472 FAIL=0 SKIP=29`；29 项 SKIP 为 bluray 自带中文/角标/不依赖 skinshortcuts 的 28 项合理跳过 + 未传 `DUNE_FM_TARBALL` 1 项；R242/R243/R244 块均 PASS |
| `bash scripts/verify-kdk` | exit 0，`errors=0 warnings=0 muted=0` |
| 皮肤三项专项 | `skin_audit.py --root packages/mediacenter/kodi-theme-bluray` 结论「全部通过」（81 XML/129 info/93 var/577 include/485 texture/263 po/355 localize/1 version/203 focus，0 失败）；`verify-skin-clean.py` exit 0；`skin_button_contract.py` exit 0 |
| `scripts/verify-addon-filteredmovies --tarball <本地缓存原包>` | 0001–0009 补丁全部应用 PASS，R240 LIKE 转义/title 排序/非法回退断言与行为单测全 PASS，XML/pyflakes/flake8/black/mypy/kdk strict 全 PASS；仅本机 pylint 4.1.3 对 0007 既有 `window_handler.py`（辅助函数内赋值属性）报 9 处 W0201——系本机 pylint 大版本差异（R244 记录环境无此项），0009 未触碰该文件，未修改 `pylintrc` 掩盖。注：向 smoke 传 `DUNE_FM_TARBALL` 时调同一脚本会产生同样 1 条 FAIL，默认 smoke 不带该参数为全绿 |
| `/etc/release-notes` 首行 | `DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta93（皮肤 2.0.0~rc171，dune-control 1.0.16，dune-features 1.0.11，dune-selftest v6.3）`（与交接单逐字一致） |
| AI PQ/VXP 恢复服务 | `aipq-engine.sh`/`vxp-engine.sh` 均含 `restore_saved`；`picture-preset-restore.service` 存在且 `After=local-fs.target Before=kodi.service`，已启用链接在 `usr/lib/systemd/system/multi-user.target.wants/picture-preset-restore.service` |
| 皮肤与入口 | `skin.bluray` addon version `2.0.0~rc171`；`DialogVolumeBar.xml` 含 `Player.VolumePercent`；`Home.xml` 含 70 个 HomeNavButton、7 个 `RunAddon(plugin.video.juku)`、7 个 typeId=1 与 7 个 typeId=2 剧库分类入口（cond2 为剧库启用且 Emby 关闭） |
| dune-control 与回写 | `script.dune-control` 1.0.16；`default.py` 含 `emby-toggle` 与 `("juku", 30651)`；`emby_writeback.py` 含 `KodiLibraryReadError`、`emby_disabled`、`is_emby_enabled`；`dune-emby-writeback.service` 含 `ConditionPathExists=!/storage/.kodi/userdata/emby_disabled` |
| FilteredMovies / TinyPPI / 自检 / sources.xml | FM 1.6.7，`sqlite_library.py` 含 `_like_pattern`/`ESCAPE`/`title`/`Invalid library request`；TinyPPI 2.13.0；`dune-selftest.sh` `SELFTEST_VER="6.3"`；项目包默认 `usr/share/kodi/config/sources.xml` 含 `programs/files/games` |
| `kodi.bin` 与打包一致性 | 安装树 `/usr/lib/kodi/kodi.bin` SHA256 `2c00abda4511ec95346c541a98236b2fd67a5e2d7b756ccbefbb06fb0a6c26ca`（大小 29,527,296 字节）；最终 `.tar` 内 `SYSTEM` md5 自校验 OK，解出 squashfs 内 `kodi.bin` SHA256 与安装树逐字节一致 |

## 四、发布产物与站点上线核对

发布目录 `/workspace/firmware-site`（线上 `https://a306768c82f888957.app.workbuddy.host`），beta92 旧包及其 `.sha256` 已从站点删除（线上请求实测返回 404）。

| 产物 | 大小（字节） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta93.tar` | 273,408,000 | `9d36173c118d72bc0c0550f78dd2925b3a26dac133be1d2ab2a1a7ca3b053cfc` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta93-Generic.img.gz` | 249,698,483 | `e1c594d90e3d9511846eb04c9cfa6bc6bb1ec059ea895a8a846493cfc0289d79` |
| `dune-selftest.txt`（自检 v6.3，由 `dune-selftest.sh` 原样复制） | 184,834 | `8c4d4b0ed8ea9fa84ceafa148d1c45429c726f934757d0e0af29bca3408eca7d` |

同步更新与线上实测（HTTPS 实测通过）：
- `index.html`：标题/版本徽标/下载卡片与下载表链接和 SHA256 改为 beta93，新增 beta93 更新亮点区块并将 beta92 标为历史版本，自检卡片升级为 v6.3 与新 SHA256，回归矩阵表补齐第 25/26 条并新增第 27 条（行号 1–27 连续）。线上 GET 200、内容与哈希一致。
- `log-paths.html`：版本、自检 v6.3 与 SHA256、文件名模板同步。线上 GET 200。
- `DuneHD-真机回归矩阵.md`（站点）：新增第 27 条（beta93 真机验收），标题/判定/自检说明统一 27 条与 v6.3。
- `/workspace/DuneHD-ProVision4K-更新日志.md`：新增 beta93 用户视角段落（含升级后音量变响的前置提醒、剧库独立安装说明），beta92 改历史版本，交付表当前包与 SHA256 更新；beta93 段无编译/测试/补丁内部细节词汇。
- 线上实测：`.tar` / `.img.gz` 及各自 `.sha256` HEAD 均 200，字节数与上表精确一致；自检脚本线上 GET 200 且下载内容 SHA256 与上表一致；旧 beta92 包 GET（含 Range）返回 404。

## 五、剧库独立交付说明（不进镜像）

按 R244 交接单 §五，剧库插件 `plugin.video.juku 0.81.6 clean` 独立安装、不打包进固件，也不要安装仓库包。本机沙箱与仓库中无该独立 zip 实体（交接包由上游单独分发），固件只包含 addon id、路由与 `plugin://` 点击回退适配。文档记录的唯一推荐包名为 `plugin.video.juku-0.81.6-linux-arm64-clean.zip`，SHA256 `bb451293e08e81e61f6abe383c24da87daab3215ae66c3c91c65515483cc3b8a`（用户侧通过 Kodi「从 zip 安装」单独安装，安装前自行核对 SHA256）。

## 六、证据目录与未闭环项

- 构建与门禁证据日志：`/workspace/cache/beta93-build-20261225/`（`release-r245.log`、`mkimage-r245.log`、`compile_check.log`、`lint-postbuild.log`、`smoke.log`、`SHA256SUMS-target.txt`、`status-r245.txt`）；构建前基线检查日志在 `/workspace/cache/pre-beta93-20261225/`。
- 未闭环项（需用户真机执行，已在回归矩阵第 27 条列出）：
  1. 双层杜比视界 FEL ISO（16193/15054/15085，含 STRM 302 转 ISO）按 DTS 配对后的长时间播放/切字幕 seek 实测不花屏、无 5s decoder timeout；MKV/HEVC 回归。
  2. 音量曲线（电视音量 33 下 50%/25%/10%/0%/100%）听感与 HDMI 透传；升级后首次播放先把音量调低。
  3. AI PQ/VXP 选档重启自动恢复与自检 21 节运行态一致、详情页搜索进 FilteredMovies。
  4. Emby 总开关关闭/重开/快速「关→开」、剧库独立安装后的主页切换与 7 槽直达、关闭期间回写暂停且收藏不误清。
  5. OSD 时间码完整到秒、「更多」TinyPPI 行在底板内；自检 v6.3 真机 FAIL=0；beta91 遗留的真机验收项（DuneRemote 扫描、8099 监控页等）一并在第 25 条核验。
