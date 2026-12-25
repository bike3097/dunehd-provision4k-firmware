# WB 交接：R244 / beta93 当日（2026-12-25）R239–R243 源码审计、构建与真机验收总单

目标版本：`1.0.1R1beta93`（不新开 beta94）
交接日期：2026-12-25
源码分支：`coreelec-21-cpm` → `origin`（`dunehd-provision4k-firmware`），以分支最新 HEAD 为准（R244 提交）
基线参考：`ce85a7a134`（R238，昨日）之后当天全部提交 R239–R243 已审计

## 一、版本矩阵（镜像必须一致）

| 组件 | 版本/内容 | 相对上一已构建 beta92 的变化 |
|---|---|---|
| 固件 | `1.0.1R1beta93` | R238→R244 累计并入，未 WB 构建 |
| Kodi | 21.3 Omega CPM；**24 个内置补丁** | 补丁 121/122/123 新增；102/119 修订（Emby 开关+取消回调、plugin:// 回退）；dovi 兼容补丁顺序不变 |
| 皮肤 | `skin.bluray 2.0.0~rc171` | rc170→rc171（R241/R242） |
| 控制插件 | `script.dune-control 1.0.16` | 1.0.15→1.0.16（R242；R240 回写异常保护、R239/R240 无版本变化） |
| 系统功能包 | `dune-features 1.0.11` | 1.0.10→1.0.11（R238；R239 新增 `picture-preset-restore.service` 并在 post_install 启用） |
| 自检 | `dune-selftest v6.3` | 0o/20p/21 节等；R239 新增 20p、21 节运行态一致性、日志包加 `vxp_preset.txt` |
| FilteredMovies | `plugin.video.filteredmovies 1.6.7 + 补丁 0001–0009` | 新增 0009（R240 SQLite LIKE 转义/title 排序/非法过滤回退） |
| TinyPPI | `script.tinyppi 2.13.0`（Dune 双补丁） | 保持 R235（旧 2.7.6 已物理移除） |
| 剧库插件 | **独立安装，不放入镜像**：`plugin.video.juku 0.81.6`（clean；0.81.4 升级版移除 UpdateAddonRepos 并清理上游/旧 clean 仓库） | 固件只适配 addon id 与路由；插件单独交付 |

Kodi 补丁序列（24 个，零 fuzz）：
`101.50 → 102 → 103 → 104 → 105 → 106 → 107 → 108 → 109 → 110 → 111 → 112 → 113 → 114 → 115 → 116 → 117 → 118 → 119 → 120 → 121 → 122 → 123 → dovi-cmv40-compat`

## 二、当天源码改动与审计结论（按真机验收主题）

### 1. R239 AI PQ / VXP 重启恢复 + 详情页搜索
- `aipq-engine.sh`/`vxp-engine.sh` 新增 `--restore`；`picture-preset-restore.service`（After=local-fs.target, Before=kodi.service）在 Kodi 前按保存档位重放；失败返回 0 保留偏好。
- 镜像核对：`/usr/lib/coreelec/aipq-engine.sh`、`vxp-engine.sh` 含 `restore_saved`；`/usr/lib/systemd/system/picture-preset-restore.service` 存在且已 enable；`/storage/.config/aipq/preset`、`/storage/.config/vxp/preset` 可读取。
- 真机：AI PQ 选「中」→重启→`/sys/module/amvideo/parameters/aipq_set_policy` 应为 1、`aipq_en=127`、`dune-selftest` 21 节「AI PQ 运行态一致」PASS；VXP 档位重启后生效；详情页右上「搜索」→关闭详情页→进入 FilteredMovies 搜索/筛选页（插件禁用时回退原生搜索）。

### 2. R240 SQLite/回写/维护脚本加固
- FilteredMovies 0009：LIKE 转义 `\`/`%`/`_` + `ESCAPE '\'`；title 排序 `COLLATE NOCASE`；between 两边界校验；非法请求转 `SQLiteLibraryError` 回退 JSON-RPC；`verify-addon-filteredmovies --tarball` 完整 PASS。
- `emby_writeback.py`：已有 Kodi 视频库打不开/PRAGMA/视图查询异常抛 `KodiLibraryReadError` → `sync_once` 跳过基线比较、保留 pending 与收藏/进度基线，`last_error=library_unavailable`。
- 补丁 102：`PurgeOrphanedEmbyPaths` 保护 `videoversion` 多版本 movie 资产；`kodi-fs-maintain.sh` 在线窗口扩为 `active|activating|reloading|deactivating|maintenance`，期间仅 fstrim 不 VACUUM/e4defrag。
- 真机：FilteredMovies 输入 `%`/`_` 不再当通配符返回全库；标题排序生效；Emby 回写库被占用时不再误清收藏（看 `emby_writeback.json` 的 `last_error` 与保留基线）；关 Kodi 瞬间维护脚本日志为 online light maintenance。

### 3. R241 皮肤 UI 时间码
- `VideoOSD.xml` 左右时间码底片 148px/标签 132px（左右边距对称 210px、距进度条 12px、8px 内边距），防 `00:00:...` 截断；`DialogFullScreenInfo.xml` 顶栏/底部与 `MusicOSD.xml` 统一 `(hh:mm:ss)`；保留更多面板 `itemgap=0` 与 416/462/508/554 边框逻辑。
- 真机：OSD 左下/右下完整显示 `hh:mm:ss` 无省略号；「更多」第 9 行 TinyPPI 在底板内；信息页/音乐 OSD 到秒。

### 4. R242 Emby 总开关 + 剧库共存（重点）
- **开关**：设置→Emby 首项「Emby 开关：已开启（点击关闭）」。关闭：取消事件/扫描/同步任务、清队列并 queue `PURGE` 删除 Kodi 库中 `emby://` 条目、写 `userdata/emby_disabled` 暂停回写，保留 `emby_session.json`；重新开启：无需重登，`forceFull=true` 全量重建 Emby 库并恢复回写 timer（marker 删除）。
- **入口切换**：Emby 关闭且剧库启用时，主页「影片/连续剧」→ `plugin://plugin.video.juku/?action=category&typeId=1|2&page=1`；其余情况走 `videodb://`；7 个底部槽位选择面板（11 项）均支持设为「剧库」，直达 `RunAddon(plugin.video.juku)`（未启用回退插件管理）。
- **点击兼容**：补丁 119 `IsVideoNavigationItem` 对 `HasAddonInfo` 保留插件信息页、对无 addon info 的 `plugin://` 条目返回 navigation → `Action(Info)` 失败后回退 `OnSelect`，剧库目录进入二级页/可播放条目直接播放，不再误弹 Kodi 原生视频详情页；`MyVideoNav` 海报 `aspectratio=keep`，16:9 剧库缩略图不拉伸。
- **审计补强（R244）**：补丁 102 `EmbyClient.cpp` 增加 `EmbyCancelTransfer` curl 取消回调，关闭/快速重开/退出时可立即中止 WebSocket 连接，避免 GUI 线程 join 旧线程卡 8s；`SetEnabled` 先写 marker 再判断运行态；`Settings.cpp` 回调已注册。
- 真机重点：
  1. 关闭 Emby：影片/剧集页 Emby 条目消失；`/storage/.kodi/userdata/emby_disabled` 存在；`systemctl status dune-emby-writeback.service` 显示 condition skipped（或 `emby_writeback.json` 不再更新）；`kodi.log` 无新 Emby 事件重连/同步。
  2. 关闭后主页影片/剧集自动进剧库分类；剧库根菜单/子目录按 OK 进剧库自己的页面不弹原生详情；底部槽设「剧库」后按 OK 打开剧库。
  3. 重新开启 Emby：先删 marker、出现全量同步日志、库重新出现、回写 timer 恢复；无需重新输入密码。
  4. Emby 开启时回归详情页/搜索插件/播放/剧库直达槽均可用；Emby 2:3 海报比例正常；快速「关→开」操作界面不卡顿。

### 5. R243 音量曲线
- 补丁 123 仅改 `AEUtil.h`：`PercentToGain` 由 60dB 线性改为平方律 `40*log10(level)`，`GainToPercent` 为逆运算；100%=0dB 不变、50%=-12.04dB（旧 -30dB，幅度 0.25 vs 0.0316，约 +18dB/7.9 倍）、25%=-24.08dB、0%=-60dB（GainToScale=0 静音）。OSD 仍显示 0–100%，无需重打皮肤/dune-control。
- 真机：电视音量 33，CoreELEC 50% 清晰可闻（不再需 >50）、40% 有轻声、25% 可辨、10% 很轻、0% 静音；100% 最大响度与旧版一致无破音；音频设置/`Player.Volume` 50% 约 -12.0dB；重启保留百分比；HDMI 直通/多声道/MKV/ISO/Emby 回归正常。

## 三、WB 必做构建步骤

1. 拉取 `coreelec-21-cpm` 最新 HEAD（R244 提交），确认工作区干净。
2. **重编 `kodi.bin`**（补丁 102/119/123 有改动；补丁总数 24）。干净基线按上面顺序全部 `--fuzz=0` 应用；`tools/emby-r146/compile_check_all.sh` 必须真实 PASS（不能 SKIP），覆盖 `P_R243` 与 `--patch "$P_R243"`。重点确认：
   - `kodi.bin`/源码含 `emby.enabled`、`STR_EMBY_DISABLED_STATUS`、`Task::Type::PURGE`、`QUEUE` 标记逻辑；
   - `AEUtil.h` 含 `40.0f * std::log10(level)`、`std::pow(10.0f, clamped / 40.0f)`，无旧 `(value - 1)*db_range`；
   - `GUIWindowVideoBase.cpp` 含 `if (item.HasAddonInfo()) ... if (item.IsPlugin()) return true;` 顺序；
   - `EmbyClient.cpp` 含 `EmbyCancelTransfer` + `CURLOPT_XFERINFOFUNCTION`。
3. **重打皮肤** `skin.bluray 2.0.0~rc171` 与 **重打 `script.dune-control 1.0.16`**（R240 回写 + R242 开关/槽位）。
4. **重打 `dune-features 1.0.11`**（R239 新增 `picture-preset-restore.service` 且 `post_install` enable；R238 selftest v6.3 也在该包）。
5. **重打 FilteredMovies** `1.6.7` 带补丁 0001–0009（`verify-addon-filteredmovies --tarball` 通过）。
6. TinyPPI 2.13.0（补丁 0001/0002）、TinyPPI 8099 v2 迁移保持 R235；不要引入旧 2.7.6。
7. 剧库插件**不要打进镜像**：用户侧单独安装最终包（见第五节）。
8. 核对镜像 `/etc/release-notes` 首行：`DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta93（皮肤 2.0.0~rc171，dune-control 1.0.16，dune-features 1.0.11，dune-selftest v6.3）`。

## 四、构建后镜像静态核对与全量门禁

- `bash tools/emby-r146/compile_check_all.sh`：显示「二十四个内置补丁」「二十四补丁全量编译检查」，24/24 应用无 `.rej/.orig`，真实交叉编译 PASS。
- 仓库/镜像内：`scripts/lint.sh -v` `FAIL=0`（Python 51 文件全过，含 R242/R243/R244 测试）；`scripts/smoke-test-dune` `PASS=354 FAIL=0`（镜像产物齐全时 SKIP 应显著下降，R242/R243/R244 块 PASS）；`verify-kdk` errors=0 warnings=0；`skin_audit.py`/`verify-skin-clean.py`/`skin_button_contract.py` PASS。
- 镜像文件核对：
  - `/usr/lib/coreelec/aipq-engine.sh`、`vxp-engine.sh` 含 `restore_saved`；`picture-preset-restore.service` 存在且在 `multi-user.target.wants`（或等价 enable 链接）。
  - `/usr/share/kodi/addons/skin.bluray/addon.xml` version=`2.0.0~rc171`；`DialogVolumeBar.xml` 含 `Player.VolumePercent`；`Home.xml` 含 70 个 HomeNavButton 与 7 个 `plugin.video.juku`。
  - `/usr/share/kodi/addons/script.dune-control/addon.xml` version=`1.0.16`；`default.py` 含 `emby-toggle`、`("juku", 30651)`；`emby_writeback.py` 含 `emby_disabled`、`is_emby_enabled`、`KodiLibraryReadError`；`dune-emby-writeback.service` 含 `ConditionPathExists=!/storage/.kodi/userdata/emby_disabled`。
  - `/usr/share/kodi/addons/plugin.video.filteredmovies/addon.xml` 1.6.7，`lib/sqlite_library.py` 含 `_like_pattern`、`ESCAPE '\\'`、`method == "title"`、`Invalid library request`。
  - TinyPPI 2.13.0、`dune-selftest.sh` SELFTEST_VER=6.3。
- 真机日志包：`dune-selftest` 应 FAIL=0（至少确认 20p/21 节与 AI PQ 运行态一致）；打包 `kodi.log`、`dune-control.log`、`emby_writeback.json`、`aipq_preset.txt`、`vxp_preset.txt`。

## 五、独立剧库插件最终交付（不集成进固件）

- **最终插件包（唯一推荐，单独安装/更新）**：`plugin.video.juku-0.81.6-linux-arm64-clean.zip`
  - 大小约 17MB；`addon id="plugin.video.juku" version="0.81.6" platform="linux-aarch64"`；
  - SHA256：`bb451293e08e81e61f6abe383c24da87daab3215ae66c3c91c65515483cc3b8a`；
  - 相对 0.81.5/0.81.4：移除每小时 `UpdateAddonRepos`/`check_addon_repo_updates`/定时循环；0.81.6 恢复个人网盘非媒体文件点击提示与只读主账号读取（`/api/private/emby/config`），不恢复 Emby 服务/路由；`service_cleaner.py` 启动时同时移除上游 `repository.juku` 与旧 `repository.juku.clean` 仓库；daemon 25 个入口 `RET` 封堵不变（原 2 + 新增 23；保留浏览/搜索/网盘登录播放/私有库浏览/播放历史/Web 17654，不写 Kodi 库、不提供 Emby 协议）；
  - `unzip -t` 无错误；11 个 Python 文件 compile/pyflakes 通过；zip 内无 `UpdateAddonRepos`；清理器 mock 实测移除两仓库且保留插件。
- **仓库包已撤下，不随插件交付**：旧 `repository.juku.clean-1.0.5.zip`（0.81.4）与更早 1.0.4 不要再安装；虽然 `repository.juku.clean` 本身是本地 `file:///storage/.kodi/addons/repository.juku.clean/` 离线源（不指向上游 URL），但使用仓库会引入 Kodi 更新检查路径，且上游 `repository.juku` 或其它仓库可凭更高版本覆盖同 id 的 clean 插件。WB 不要把任何剧库仓库包放进镜像。
- 安装：Kodi「设置→插件→从 zip 安装」只选 `plugin.video.juku-0.81.6-linux-arm64-clean.zip`（覆盖 0.81.4）；启用后按 R242 真机项验证剧库槽位/主页切换/点击二级页与播放；若此前装过上游/旧 clean 仓库，插件启动时自动清理，之后 Kodi 不存在该插件的自动更新源。
- 说明：daemon 为闭源二进制入口级封堵，未重新编译源码；后续官方升级需按新符号地址重打补丁，不能直接套用旧偏移。

## 六、已知限制

- 本机无完整交叉构建树/FFmpeg 开发头文件，无法编译完整 `kodi.bin`；`GUIWindowVideoBase.cpp` 仅补丁应用 + 人工复核，最终以 WB `compile_check_all.sh` 真实 PASS 为准。
- beta93 尚未 WB 构建；以上真机项均为待验收口径，不在文档中冒充已通过。
- 剧库插件独立维护，固件只适配其 addon id、`action=category&typeId=1|2&page=1` 与 `plugin://` 点击回退；若未来剧库改动路由/页面模式需同步复测。
- 若电视音量 33 下 50% 听感仍偏轻/偏响，按用户听感微调补丁 123 公式系数并重编 kodi.bin，不改驱动/ALSA 增益。

---

## 七、WB 执行回执（2026-12-25，已构建上线，真机验收待执行）

- 源码已拉取至 R244 最新（`6a5b718bc6`），并由独立审计专家复核 R238–R244 源码；审计发现 3 项非阻断问题（补丁 102 XFERINFO 临时 `std::function` 悬垂地址、回写途中不复查 Emby 开关、音量曲线非有限值兜底不对称）与 1 处补丁 122 hunk 头既有偏移，已按系统化问题定位流程以 **R245** 最小修复并入 beta93（`DUNE_RELEASE_TAG` 不变）。
- 含 R245 的最终 `scripts/image release` + `mkimage` 均 exit 0；`compile_check_all.sh` 24 补丁零 fuzz、交叉编译 45/45 PASS；`lint.sh -v` FAIL=0 SKIP=0；`smoke-test-dune` PASS=472 FAIL=0 SKIP=29（均为 bluray 皮肤合理 SKIP 与未传 FM 包参数）；`verify-kdk` 0/0；皮肤三项全 PASS。
- 第三节全部镜像核对项实测通过（含 `/etc/release-notes` 首行、`picture-preset-restore.service` 已 enable 且位于 `usr/lib/systemd/system/multi-user.target.wants`、Home 7 槽 juku 与 typeId 路由、各插件版本号）；tar 内 `SYSTEM` 与安装树 `kodi.bin` SHA256 `2c00abda...6ca` 一致。
- 固件已上线发布，站点已撤下 beta92 包（线上实测 404）：
  - `.tar` SHA256 `9d36173c118d72bc0c0550f78dd2925b3a26dac133be1d2ab2a1a7ca3b053cfc`
  - `-Generic.img.gz` SHA256 `e1c594d90e3d9511846eb04c9cfa6bc6bb1ec059ea895a8a846493cfc0289d79`
  - 站点 `dune-selftest.txt` v6.3 SHA256 `8c4d4b0ed8ea9fa84ceafa148d1c45429c726f934757d0e0af29bca3408eca7d`（线上 GET 200 哈希一致）
- 完整回执与门禁/剧库独立包/工具版本说明见 `docs/fix/BETA93_WB_BUILD_RECEIPT.md` 与 `docs/fix/R245_audit_fix.md`。第二、四节所列真机验收项与回归矩阵第 27 条仍为待用户真机执行，未冒充已通过。
