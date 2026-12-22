# R216 beta75 控制页面板 / OSD / TinyPPI / Android 特性与 AC3 修复

## 1. 本轮日志与截图证据

来源：`dune-control.log`（2026-12-22 22:10–22:16，beta75 真机）+ 4 张真机截图。

| 现象 | 日志/截图证据 | 根因 |
|---|---|---|
| 图一 TinyPPI 无法通过 App 连接 | TV 设置页：网页仪表板开，端口 8099，访问令牌 `FLMXLEHY`，读取也需要令牌开 | App 令牌输入为隐藏密码框，无法核对；接口令牌严格区分大小写（TinyPPI 令牌固定大写字母+数字），手机输入法常自动小写/首字母大写导致 401；App 无仪表板地址展示/打开入口 |
| 图二 插件信息页显示不全 | 描述只显示 4 行，末尾“硬件。”被裁 | `DialogAddonInfo.xml` 描述 textbox 高度 230，Small 字号实际行高约 50px 只能放 4 行 |
| 图三 注册本机写入失败 | 22:11:20/32/46 `--enrolled` rc=1；22:11:21/33/48 `--enroll` rc=1；`device-guard.sh: line 95: /flash/device-guard/allowlist.json: No such file or directory`、`[guard] 错误: 写入 allowlist 失败` | 真机 `/flash` 运行时为只读；`do_enroll` 只 `mkdir -p` 后直接重定向写入，且忽略 mkdir 失败；`do_reset` 在 ro 下 `rm -f` 也会静默假成功 |
| 图四 OSD「更多」缺行 | 面板只显示标题+停止/静音/音轨/视频设置/画质/播放信息/书签/设置 8 行，底部 TinyPPI 行未显示，最后一行贴边 | 背景高度组用 `Control.IsVisible(70023)` 判断 TinyPPI 行，grouplist 子项下该条件不可靠，按 8 行取 416 高，9 行内容被裁掉 |
| 日志：安卓分区特性卡死 | 22:11:59、22:12:52 两次 `exec android-super.py features`；22:13:29、22:14:22 两次 `超时 90s`；直到 22:15:41 才返回 `rc=-9 ok=False`、`features -> 失败` | 首次扫描需导出约 1.2GB 多段 ext4 镜像，90s 偏紧；两次触发并发共用 `/storage/super/.features-*.img` 与挂载点；`_run_super` 超时后 `p.communicate()` 二次阻塞直到子进程真正退出 |
| 日志：音频 AC3 菜单失败 | 22:12:29/31/32 连续 `[NAV] 音频菜单选择 idx=0` → `[AUDIO] 当前 AC3 转码=None` → `[NOTIFY] 失败` | `Settings.GetSettingValue(audiooutput.ac3transcode)` 失败时旧逻辑直接弹失败并退出，没有记录 RPC 原始错误，也不允许手动写入 |

## 2. 修复内容

### 2.1 device-guard `/flash` 只读注册（图三）
文件：`packages/addons/script/dune-features/scripts/device-guard.sh`
- 新增 `flash_is_ro()` 读取 `/proc/mounts` 判断 `/flash` 是否 ro。
- 新增 `flash_begin_rw()` / `flash_end_rw()`：仅当 `SYSROOT` 为空（真实系统）且 `/flash` 为 ro 时执行 `mount -o remount,rw /flash`，写完 `sync` 后 `mount -o remount,ro /flash`；remount 失败明确报错返回 1；`SYSROOT` mock 模式绝不调用 mount。
- `do_enroll`：写 `${ALLOWLIST}.tmp.$$` 后 `mv -f` 原子替换，`sync` 写盘，再校验 JSON 并写持久状态；任意失败清理临时文件并恢复只读。
- `do_reset`：同样在 rw 窗口内删除 allowlist/状态文件，失败返回非 0，不再静默假成功。

### 2.2 OSD「更多」浮层高度（图四）
文件：`packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`
- 用与菜单行显隐完全相同的原始条件替换 `Control.IsVisible(70018/70019/70023)`：
  - `P = Integer.IsGreater(Playlist.Length(video),1) + !VideoPlayer.Content(LiveTV)`
  - `D = VideoPlayer.HasMenu + !VideoPlayer.Content(LiveTV)`
  - `T = System.AddonIsEnabled(script.tinyppi) | String.IsEqual(Window(home).Property(TinyPPI.Service),1)`
- 8 个互斥背景组按 P/D/T 的组合切 416/462/508/554 四档高度（基础 8 行 416；每多一行 +46；最大 11 行 554，底 804，距进度条仍有 24px）。
- 画质三档子面板 `70104` 的播放列表 +46 跟随条件改为 `!VideoPlayer.Content(LiveTV) + Integer.IsGreater(Playlist.Length(video),1)`。

### 2.3 插件信息页描述裁切（图二）
文件：`packages/mediacenter/kodi-theme-bluray/files/1080p/DialogAddonInfo.xml`
- 描述 textbox：`posy=252 height=230` → `height=390`（约 7 行），保留 autoscroll 作为超长描述兜底。
- 截图 panel：`posy=500 height=200` → `posy=654 height=150`，itemlayout/focusedlayout 高 190 → 140，内部图高 182/178 → 132/128，避免与描述重叠或越出面板。

### 2.4 Android super features 并发与超时
文件：`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py`、`packages/addons/script/dune-control/default.py`
- `android-super.py`：新增 `acquire_features_lock(dest)`（`/storage/super/.features.lock`，`flock LOCK_EX|LOCK_NB`），拿不到锁立即输出 `[busy]` 并返回 3；持锁后清理上次强杀残留的 `.features-*.img`；导出多段分区前向 stderr 打印进度（flush=True）。
- `dune-control._run_super`：默认超时 90s → 240s；新增 `_kill_process_tree()`，`start_new_session=True` 后用 `os.killpg(SIGKILL)` 杀进程组，`wait(timeout=3)` 有限等待，超时则关闭 stdout pipe 直接返回，不再二次无限 `communicate()`。
- `_run` 同样改为独立进程组 + `_kill_process_tree()`。

### 2.5 AC3 转码读取失败
文件：`packages/addons/script/dune-control/default.py`
- `_setting_bool_get` 对 RPC error 记录原始错误；新增 `_setting_bool_set_detail` 返回 `(ok, 原始返回 JSON)` 并记日志。
- `_pick_ac3_transcode`：读取为 None 时不再直接退出，仍列出“开启/关闭”选项让用户手动写入；写入失败时显示 RPC 原始返回内容，便于判断是设置项不可用还是写入被拒。

### 2.6 TinyPPI App 连接
文件：DuneRemote `TinyPpiClient.kt`、`RemoteMappers.kt`、`TinyPpiSettings.kt`、字符串与单元测试
- 令牌输入改为明文可见，避免手机端无法核对；`normalizedTinyPpi()` 去首尾空格并转大写（`Locale.US`）。
- `TinyPpiClient.getJson`：收到 401 且令牌含小写时，自动用大写令牌重试一次后再报 `error_tinyppi_401`。
- 新增 `TinyPpiClient.hostOnly/dashboardUrl`，配置弹窗显示 `http://<设备IP>:<端口>/` 并新增「打开网页仪表板」按钮（调用系统浏览器）。
- 说明文案更新为“访问令牌直接显示在电视端 TinyPPI 设置页”。
- 单元测试：原 `abcd1234` 保存期望更新为 `ABCD1234`，新增令牌归一化与仪表板地址用例。

## 3. 修改文件清单

- `packages/addons/script/dune-features/scripts/device-guard.sh`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogAddonInfo.xml`
- `packages/addons/script/dune-control/default.py`
- `packages/addons/script/dune-control/addon.xml`（1.0.14 → 1.0.15）
- `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py`
- `scripts/smoke-test-dune`
- `projects/Amlogic-ce/devices/Amlogic-ng/options`（beta76 → beta77）
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta77`
- `docs/fix/R216_beta75_control_ui_fix.md`、`docs/wb-followup-R216.md`
- DuneRemote：`app/build.gradle.kts`（1.3.10/22 → 1.3.11/23）、`TinyPpiClient.kt`、`RemoteMappers.kt`、`TinyPpiSettings.kt`、`values/strings.xml`、`values-en/strings.xml`、`TinyPpiAdaptationTest.kt`

## 4. 本机验证与真机待验收

### 4.1 本机复测结果（2026-12-23）

- `sh -n`（device-guard.sh）、`python3 -m py_compile`（default.py / android-super.py）通过；VideoOSD.xml / DialogAddonInfo.xml XML 解析通过。
- `scripts/smoke-test-dune`：**PASS=322 FAIL=0 SKIP=113**（SKIP 全部为无构建镜像时的镜像级判据）。
- `scripts/lint.sh -v`：**FAIL=0 SKIP=1**（Python/Shell/C/kdk 全通过；仅交叉 aarch64 ASan 因工具链未安装 SKIP）。
- `scripts/verify-kdk --strict`：**errors=0 warnings=0**。
- device-guard.sh mock 回归：ro `/flash` 场景下 enroll→status(enrolled)→reset→status 全部通过，mock 模式不调用 mount。
- DuneRemote v1.3.11（versionCode 23）：`testDebugUnitTest` **76/76 PASS**（0 failures / 0 errors / 0 skipped）；`detekt` **0 issues**；`lintDebug` **No issues found**；`assembleRelease` 成功并通过 APK Signature Scheme v2 校验，包名 `com.dunehd.remote`，versionName 1.3.11。
- DuneRemote APK：`DuneRemote/apk/DuneRemote-v1.3.11.apk`（2,288,524 字节），SHA-256 `ec12a778a34589954e00c2e0ead5f3134e30a2d8dce7998e33d021385393cda7`。
- 固件 R216 已提交并推送：`coreelec-21-cpm` @ `7fa16d8d80`（fix(control): R216 beta77 /flash allowlist, OSD/TinyPPI, addon info, super scan & AC3）。


- 本机可验证：device-guard mock 注册/查询/重置；`sh -n`、Python 语法、XML 解析；`scripts/smoke-test-dune`；`scripts/lint.sh -v`；`scripts/verify-kdk --strict`；DuneRemote `testDebugUnitTest`、`detekt`、`lintDebug`、`assembleRelease`。
- 需 WB 构建机：CoreELEC 完整镜像（本机无交叉构建树，不能本机重编 kodi.bin/镜像）；script.dune-control 1.0.15 与 dune-features 脚本重打包。
- 真机验收项：
  1. 系统菜单「注册本机」成功，`/flash/device-guard/allowlist.json` 存在且 JSON 合法；`mount | grep /flash` 为 ro；重启后 `--enrolled` 返回 0。
  2. 播放视频打开 OSD → 更多：菜单完整显示最后一行 TinyPPI，且面板底边不穿过最后一行；有播放列表/碟片菜单时高度继续自适应。
  3. 插件 → 程序插件 → DuneHD Enhancements → 信息：描述全量显示，无半行裁切；截图/关闭按钮不重叠。
  4. 系统 → 安卓分区特性：首次扫描显示进度并在 240s 内返回结果；扫描中再次点击立即提示 busy；超时不再卡住 UI。
  5. 音频 → AC3 转码：不再读完直接报失败；可手动写入，失败时看到 RPC 详情。
  6. DuneRemote v1.3.11：TinyPPI 配置页能看到令牌与仪表板地址；用 `FLMXLEHY`（或全小写）测试连接成功；打开网页仪表板可访问。
