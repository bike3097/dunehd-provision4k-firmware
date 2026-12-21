# WB 交接：beta71 构建与 R183–R190 真机验收（2026-12-21）

> 交接对象：WorkBuddy（构建机 + 真机）
> 分支：`coreelec-21-cpm`
> 本机基线：`7e701ce795`（R189）+ 本轮 R190 审计清理（本提交）
> 说明：本 VM 为 x86_64，无 ARM 交叉工具链、无 Kodi 构建目录与真机，只能完成静态/宿主侧检查；以下 P0/P1 必须在构建机和真机完成，P0 未关闭不得发布。

---

## 一、当前源码状态与 beta70 的差异（必读）

### 1. 已发布 beta70 不包含本轮改动

- `1.0.1R1beta70` 发布提交 `ce53e4e203`：皮肤 `2.0.0~rc148`、`dune-control 1.0.9`，且回执明确 **kodi.bin 复用缓存**。
- 当前分支在 beta70 之后新增 R183–R190，**改了 Kodi C++ 补丁**并新增一个内核补丁，**不能再复用 beta70 的 kodi.bin**。

| 提交 | 内容 | 影响包 |
|---|---|---|
| `72a56d5bc8` R183 | Emby 重复/失效 TV show 行清理与日志 | Kodi（`kodi-102-native-emby.patch`） |
| `33f8baccf7` R184 | Emby 播放缓存清理/单条失效重试、视频库孤儿 Emby 文件/路径回收；`compile_check.py` 支持 `-isystem` | Kodi、`tools/emby-r146` |
| `9f8dd25227` R185 | 新增 `kodi-105-video-nav-info-click.patch`：普通 list/panel 容器执行 `<onclick>Action(Info)</onclick>`，修复海报墙点击直接播放 | Kodi（新补丁） |
| `4209904a9d` R186 | 详情页 UI 重构、模态跳转修复；`dune-control 1.0.10` 新增 `favorite` 命令 | 皮肤、`script.dune-control` |
| `a9f2c016e9` R187 | 主界面真实 OPPO UDP-203 风格 + 64×64 圆形玻璃电源 | 皮肤 |
| `b8aba41b64` R188 | 左上 oppo 字标按官方实测 192×30、位置 (80,60) | 皮肤 |
| `7e701ce795` R189 | 公共 `OppoWordmark` 统一主页/加载页/详情页字标，删旧烘焙图 | 皮肤 |
| 本轮 R190 | 清 TopBar 死品牌控件、更新皮肤描述、`compile_check_all.sh` 纳入 R185 补丁 | 皮肤、`tools/emby-r146` |

### 2. 当前源码版本

- 皮肤：`2.0.0~rc153`（`packages/mediacenter/kodi-theme-bluray/files/addon.xml`、`package.mk`）
- `script.dune-control`：`1.0.10`
- 版本单点：`projects/Amlogic-ce/devices/Amlogic-ng/options` 中 `DUNE_RELEASE_TAG="1.0.1R1beta70"` **尚未升级**（beta70 已发布，不能覆盖）；请 WB 发布时升为 `1.0.1R1beta71`，新增 `release-notes-1.0.1R1beta71`，同步站点 `build.py` / 更新日志 / 下载区 / selftest 版本记录。

---

## 二、P0：构建机必须执行

### P0-1 拉取并核对源码

```bash
git fetch origin coreelec-21-cpm
git checkout coreelec-21-cpm && git pull --ff-only
git log --oneline -10   # 必须含 R183–R190
grep -n 'version="2.0.0~rc153"' packages/mediacenter/kodi-theme-bluray/files/addon.xml
grep -n 'version="1.0.10"' packages/addons/script/dune-control/addon.xml
grep -n 'PurgeOrphanedEmbyPaths\|InvalidatePlaybackCache\|ClearPlaybackCache' \
  projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch
ls -l projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-105-video-nav-info-click.patch
grep -n 'PKG_KODI_USE_LTO=""\|-fno-lto -fno-ipa-icf' projects/Amlogic-ce/packages/mediacenter/kodi/package.mk
```

### P0-2 强制重编 Kodi（禁止复用 beta70 的 kodi.bin）

R183/R184 修改 `kodi-102-native-emby.patch`，R185 新增 `kodi-105-video-nav-info-click.patch`，**必须重新应用补丁并重编 Kodi**；同时强制重装皮肤与 dune-control。

```bash
# 路径按构建机实际 PROJECT/DEVICE 与 build 目录调整；确认 R164 的禁 LTO/ICF 仍生效
rm -rf build.*/build/kodi-e0614* build.*/sources/kodi/kodi-e0614* \
       build.*/stamps/kodi/* build.*/packages/mediacenter/kodi/*
rm -rf build.*/stamps/kodi-theme-bluray/* build.*/stamps/script.dune-control/* \
       build.*/build/kodi-theme-bluray-* build.*/build/script.dune-control-*
export CCACHE_DISABLE=1

# 按既有 builder 方式执行（以下为参考）
env PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release 2>&1 | tee /tmp/r190-release.log
env PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image mkimage 2>&1 | tee /tmp/r190-mkimage.log
```

构建日志必须确认：

1. `kodi-102-native-emby.patch` 与 **`kodi-105-video-nav-info-click.patch` 均实际应用成功**，无 fuzz/reject；
2. Kodi 编译参数仍含 `-fno-lto -fno-ipa-icf`，`kodi.bin` 时间戳晚于本轮清理时间（不能沿用 beta70 的旧二进制）；
3. 皮肤 `rc153`、`dune-control 1.0.10` 实际重装进镜像；`detail_brand_oppo_cinema.png` 不再进镜像，`oppo_wordmark.png` 为 192×30。

### P0-3 构建后门禁

```bash
# 1) 干净基线三补丁零 fuzz 应用 + 全量受检 cpp 编译（本轮已把 kodi-105 纳入，必须成功）
bash tools/emby-r146/compile_check_all.sh 2>&1 | tee /tmp/r190-compile-check-all.log

# 2) Kodi ABI / 二进制门禁（R164 起沿用）
python3 projects/Amlogic-ce/packages/mediacenter/kodi/scripts/verify-kodi-bin.py --self-test
python3 projects/Amlogic-ce/packages/mediacenter/kodi/scripts/verify-kodi-bin.py <build>/kodi.bin

# 3) 静态/皮肤/协议门禁（建议双轮）
bash scripts/lint.sh -v 2>&1 | tee /tmp/r190-lint.log
bash scripts/asan-aarch64.sh 2>&1 | tee /tmp/r190-asan-aarch64.log
bash scripts/smoke-test-dune 2>&1 | tee /tmp/r190-smoke-image.log
(cd packages/mediacenter/kodi-theme-bluray && \
  ant -f verify/build.xml validate audit kdk 2>&1 | tee /tmp/r190-skin-ant.log)
python3 scripts/skin_button_contract.py 2>&1 | tee /tmp/r190-skin-contract.log
```

验收要求：

- `compile_check_all.sh`：三补丁 `.rej/.orig` 为 0，Emby + FastVFS + **`GUIBaseContainer.cpp`** 全部编译通过（本机缺构建树无法跑，这是 P0 重点风险项）。
- `verify-kodi-bin.py`：ABI 门禁 PASS；确认 `kodi.bin` 已重编、含 R183/R184/R185 新代码。
- `lint.sh -v`：构建机应 `FAIL=0 SKIP=0`（含 aarch64 交叉 8 组、host ASan+UBSan 8 组）；`asan-aarch64.sh` 8 组 PASS（用户要求连续 2 轮）。
- `smoke-test-dune`：镜像存在时 `FAIL=0`；如仍有 SKIP 逐条说明。本机无镜像结果为 `PASS=298 FAIL=0 SKIP=111`（带 Ant PATH；SKIP 全为镜像级判据）。
- 其他沿用 beta70 门禁：`skin_button_contract.py` 78 项、`verify-skin-clean`、`run_tests.sh` 78/0（本机已跑 78/0）、`fastvfs-harness` 36/0、`compile_check_dvl5.sh` 2/2。

---

## 三、P1：真机验收清单（R183–R190 重点）

### 3.1 海报墙 → 详情页（R185 内核补丁，最高优先）

1. 电影/剧集/单集：海报墙视图（panel 51）与列表视图（list 50）按 OK / 鼠标左键，应进入 `DialogVideoInfo`（12003）详情页，**不得直接起播/续播**。
2. 详情页默认焦点为播放按钮，按 OK 才起播；返回键关闭详情页回到海报墙并保持原位置。
3. 目录项 `..` 按 OK 仍返回上一级目录，不被 `Action(Info)` 吞掉。
4. 回归其他普通 list/panel 窗口（音乐、图片、文件管理器等）点击/返回行为不变，不能出现点击无响应或错误弹窗。
5. 若失败：记录窗口/视图、按键动作、`/storage/.kodi/temp/kodi.log` 与 crashlog（脱敏），并确认补丁确实编译进 `kodi.bin`。

### 3.2 影片详情页（R186 + R189）

1. 对照参考图核对：全屏剧照、柔和遮罩、左上 `oppo CINEMA`（公共 192×30 字标 + 本地化 CINEMA 标签，与字标垂直居中）、评分/年份/类型、三行简介、ISO 格式徽标、青绿播放胶囊、完整文件路径、底部分段进度条。
2. 右上「首页/收藏/搜索/设置」四键都能跳转（先关闭模态详情页，不再被模态窗口拦截）。
3. 心形收藏：按一次提示已加入、再按提示已移出；到收藏夹核对实际增删；电影/单集/剧集/季分别验证；禁用 `script.dune-control` 时回退先关闭详情页再开收藏夹。
4. 「选集」仅剧集显示并可进入对应季/集列表；返回按钮回海报墙；无 `▷` 缺字豆腐块；无续播/无预告/无导演时对应按钮自动隐藏。

### 3.3 主界面 / 加载页 / 字标（R187–R190）

1. 主界面：左上仅白色 `oppo`（192×30，位置 80,60），无旧「蓝光」品牌、水印、版本调试文字与顶部暗幕；右上时间/日期；圆形玻璃电源失焦/聚焦样式正确，OK 打开关机菜单，遥控上/下链路（电源 ↔ 底栏）正常。
2. 底部：半透明冷灰蓝玻璃栏、无金线；7 个槽位 260×300，选中项向上抬升 80px 为蓝色渐变块 + 白图标白字；左右切换底座跟随；7 个槽位（含自定义入口）均正常。
3. 黑金主题：底栏切金色版，抬升底座/图标/文字随主题染色一致；切换主题后无残留蓝/金色错配。
4. 起播加载页：整屏蓝底、oppo 字标居中（192×30，x864/y430）、白环旋转正常；非播片场景仍为压暗 + BD 环。
5. 详情页 `oppo CINEMA` 字标与主界面同源；检查 Kodi 插件信息页皮肤描述已是新文案。

### 3.4 Emby 旧链接/重复清理（R183 + R184）

1. 构造旧数据：重复 TV show 行、失效/重复 `emby://` 文件与空路径行、播放缓存旧 URL（或切换 Emby 服务端播放链接）。
2. 同步/清理后日志应出现（关键词）：
   - `EmbyLibrary: removing stale/duplicate TV show row ... (idShow=...)`
   - `EmbyLibrary: cleanup scanned ... TV show rows, removed ... stale/duplicate TV show rows`
   - `EmbyService: playback cache cleared (... entries, reason=login|logout|sync-start|sync-complete|sync-failed|sync-cancelled)`
   - `EmbyService: playback cache invalidated for <itemId>`
   - `CEmbyFile: reopened Emby item <itemId> after playback cache invalidation`
   - `CEmbyFile: failed to open refreshed stream for <itemId> after cache invalidation`
   - `EmbyLibrary: cache cleanup removed N orphaned Emby files and M empty paths`
3. 旧链接切换后重扫：视频库只剩一条目标条目，不重复；旧条目点击不再播放失效；新链接可正常起播。
4. 播放 Emby 电影、ISO、STRM 302、MKV/MP4 各至少 1 次；拖动/暂停/停止/切集正常；长播 ≥ 10 分钟无异常。
5. 数据库完整性：如设备有 sqlite3，先备份再查 `PRAGMA integrity_check;`；确认无孤儿 `emby://` 文件/空 path 残留。
6. 日志脱敏后再回传：确保无 `api_key=`、`X-Emby-Token`、账号密码、带签名 URL 明文。

### 3.5 既有回归

- 沿用 beta70 真机 18 条与历史清单（见 `docs/wb-handoff-consolidated-R159.md`、`docs/fix/BETA70_WB_BUILD_RECEIPT.md`），重点回归蓝光 ISO 播放/续播、DV L5 字幕、FastVFS 缓存、待机/重启/关机与网络。

---

## 四、当前本机未完成项（需 WB 接手）

| 项目 | 本机情况 | WB 需完成 |
|---|---|---|
| aarch64 交叉 ASan | 工具链未安装，lint `SKIP=1` | `scripts/asan-aarch64.sh` 与 lint 交叉 8 组连续 2 轮 PASS |
| Kodi 三补丁编译检查 | 无 build 目录/`compile_commands.json`，`compile_check_all.sh` SKIP | 构建机执行，必须覆盖 `GUIBaseContainer.cpp` 并 0 reject |
| R185 内核补丁 | 仅 `patch --dry-run` / smoke 静态断言 | 实际重编链接 + 真机点击验证（重点 §3.1） |
| Emby 补丁（R183/R184） | 干净基线打补丁成功 + 宿主单测 78/0 | 实际交叉编译 + 真机日志/数据库/播放验证（§3.4） |
| 皮肤 UI（R186–R190） | kdk 0/0/0、audit、smoke 通过 | 真机两主题渲染/焦点/按键/字标尺寸验收（§3.2/3.3） |
| 镜像构建 | 无 image/target，smoke 111 条镜像判据 SKIP | 按 P0-2 重建 beta71 镜像并跑镜像级 smoke |
| 版本/发布 | 源码版本仍指向 beta70 | 升 beta71、补 release notes、站点与更新日志同步 |
| Gitee 推送 | 历史凭证过期（见 beta70 回执） | 如需 Gitee 同步，由 WB 更新凭证并推送 |

已有历史第三方告警（tinyxml2 `_pool`/printf portability、上游 addon Python/Shell 告警等）不属本轮新增，处理口径沿用 `docs/wb-full-sweep-handoff.md` / `docs/wb-handoff-consolidated-R159.md`，不阻塞本轮 beta71，但请在回执中说明是否接受。

---

## 五、回报要求

- 每个修复单独 commit，标题写明 `fix(...)` / `R19x ...` 并关联本文件条目。
- 附：beta71 产物 SHA-256、`r190-release.log` 中补丁应用与 Kodi 重编证据、`verify-kodi-bin.py` 输出、`compile_check_all.sh` 结果（含 `GUIBaseContainer.cpp`）、两轮 `lint.sh -v` / `asan-aarch64.sh`、镜像级 `smoke-test-dune`、`run_tests.sh`、`fastvfs` 汇总。
- 真机验收按 §3.1–§3.5 逐项记录设备/版本/输入/实际结果；日志先脱敏再提交。
- 若 P0 任一项失败：不要发布 beta71，把失败项、日志与复现步骤回传继续定位。
