# R227–R236 问题总结与修复结果（beta83–beta91）

日期：2026-12-24
覆盖轮次：R227–R236（对应 beta83–beta91；beta83–beta90 未单独构建，全部随 beta91 进入镜像）
最终版本：`1.0.1R1beta91`（`skin.bluray 2.0.0~rc169`、`script.dune-control 1.0.15`、`script.tinyppi 2.13.0`、`dune-features 1.0.10`、`dune-selftest v6.2`，Kodi 21 个内置补丁）
输入来源：beta82 真机日志包（`dune-logs-v5.4-*`、`kodi-debug.log`、两次关机 crashlog、截屏 PNG、电视照片）、R236 4Pro 硬件与 DuneRemote 配套复核、全量源码与插件审计

## 一、总览

本轮按「真机日志/截图 → 定位根因 → 最小源码修复 → 门禁与两轮复测 → WB 构建」闭环，共处理 **6 大类、22 项**问题。所有运行时修复均已随 beta91 编译进入镜像；静态审计与编译检查见 `docs/fix/R234_audit_retest_fix.md`、`docs/fix/BETA91_WB_BUILD_RECEIPT.md`。

| 类别 | 轮次 / 版本 | 问题数 | 状态 |
|---|---|---|---|
| 自检与 beta82 六项验收只读证据 | R227 / v5.4 | 1 | 已修复，随 beta91 生效 |
| 真机日志缺陷与界面裁切 | R228 / beta83–84 | 8 | 已修复，随 beta91 生效 |
| TinyPPI 8099 Web 仪表板默认关闭 | R229 / beta84 | 1 | 已修复，随 beta91 生效 |
| 播放中截屏花屏、关机异常、自检误报 | R230 / beta85 | 3 | 已修复，随 beta91 生效 |
| 影片根页点击无反应、空「已观看 / %」、默认图标缺失 | R231 / beta86 | 3 | 已修复，随 beta91 生效 |
| 启动 debug 噪声收口 | R232 / beta87 | 3 | 已修复，随 beta91 生效 |
| 审计复测发现的二次缺陷 | R233 / beta88 | 3 | 已修复，随 beta91 生效 |
| 全量源码/插件全家桶审计修复 | R234 / beta89 | 3 | 已修复，随 beta91 生效 |
| TinyPPI 2.13.0 升级、旧 2.7.6 清理与 8099 不可访问 | R235 / beta90 | 3 | 已修复，随 beta91 生效 |
| 4Pro 硬件复核与 DuneRemote 发现链路错配 | R236 / beta91 | 2 | 已修复，待真机验证 |

## 二、逐项问题与修复结果

| 编号 | 现象 / 日志证据 | 根因 | 修复 | 验证结果 |
|---|---|---|---|---|
| P01（R227） | v5.3 无法集中给出 beta82 六项真机验收的只读证据 | 缺少旧插件残留、R223 皮肤跳转、旧 ISO 页缓存、`dmesg` 六类噪声的显式判定 | `dune-selftest v5.4` 新增 20i 只读证据节，日志包补采 `legacy-addons-cleanup.log` | 真机 v5.4 报告 `PASS=144 WARN=1 FAIL=0`，证据链可用 |
| P02（R228-1） | 播放 ISO/MKV 每 ~10s `Player.GetItem failed: Invalid params.`（464 条）及 880 行 JSONRPC 枚举告警 | `script.dune-control/service.py` 请求了 `List.Fields.All` 中非法的 `movieid` 字段 | 删除 `movieid`，沿用顶层 `item.id` 兜底 | 重启后 `kodi.log` 0 error / 0 warning |
| P03（R228-2） | 播放 4K MKV 出现 `CCurlFile::Open ... /api/strm/play/.../n/ 404` 与 `GetDirectory - Unable to get http directory` | 外部字幕父目录扫描命中 FastVFS HTTP(S) 直读地址，该地址不支持目录列表 | 补丁 110 在 `OpenInputStream` 对 FastVFS 命中 HTTP(S) 跳过 `ScanForExternalSubtitles`，保留 Emby 项内字幕 | 404 父目录枚举消失，字幕正常 |
| P04（R228-3） | 向导完成报 `installaddon called with invalid number of parameters (should be: 1, is 0)` | `CoreELEC-settings/oeWindows.py` 无条件传空语言参数 | 新增 `patch-r228-wizard-installaddon.py`，仅非空时调用 | 向导默认语言完成无报错，构建期幂等 |
| P05（R228-4） | `event0/1/2/3/5: /usr/bin/evrepeat ... failed with exit code 1` | 无 `EV_REP` 能力设备对 `EVIOCGREP/EVIOCSREP` 返回 `ENOSYS`，udev 规则对所有 event* 执行 | C 补丁对 `EINVAL/ENOTTY/ENOSYS` 静默退出；`70-input-repeat.rules` 加 EV_REP 能力位过滤 | journal 无 evrepeat 失败 |
| P06（R228-5） | v5.4 唯一 WARN：FilteredMovies 系统预装版本「未知」 | `addon.xml` 的 id 与 version 分行，单行 `sed` 解析为空 | selftest v5.5 合并换行后解析，新增 20j-1 | WARN 消除 |
| P07（R228-6/7） | 插件简介末行、OSD「更多」第 9 行 TinyPPI、TinyPPI 设置页底部说明被裁 | 简介框 390≈7 行不足 8 行；OSD 面板缺 TinyPPI 服务属性；设置对话框 900/说明框 64 过矮 | `DialogAddonInfo.xml`、`DialogAddonSettings.xml` 调整高度；TinyPPI 启动写 `Window(home)` 的 `TinyPPI.Service=1`；皮肤 rc168 | 照片复核文字完整显示 |
| P08（R228-8） | 照片中 `device-guard.sh: line 95: /flash/device-guard/allowlist.json: No such file or directory` | 该照片为 pre-R216 旧脚本 | R216 已修（本次确认 beta82 现脚本无此问题，line 95 为 sysroot 守卫，写入前 remount rw + mkdir + 原子替换） | beta82 新日志无该校验失败 |
| P09（R229） | 全新刷机后 TinyPPI 8099 从未监听，无 `dashboard listening on` 日志 | 上游 `settings.xml` 的 `web_enabled` 默认 `false`，与 beta75 旧 profile 已手动开启的状态不同 | 补丁 0006 将默认改 `true`，新增 `.dune_web_default_v1` 一次性迁移，保留用户主动关闭；selftest v5.6 增 20j-6 | mock 实测 `GET /api/hello` 200、首页 200，二次启动尊重用户关闭 |
| P10（R230-1） | 播放中 `screenshot00001.png` 与暂停后 `screenshot00002.png` 红绿竖条、灰白噪点、字幕重排重复 | `CScreenshotSurfaceAML::Capture()` 未整屏清屏即 `glReadPixels`，后缓冲未覆盖区保留旧 AFBC/GPU 数据；`CaptureVideoFrame` 失败静默跳过，alpha 被强制 0xFF | 补丁 114：保存 GL 状态、关闭剪裁+全通道写掩码、`glClearColor(0,0,0,0)` 整屏清屏、`MarkDirty()`、`glFinish()`、按 viewport 读取并诊断 `/dev/amvideocap0` 失败 | 待真机截屏复核（beta91 验收第 25 条） |
| P11（R230-2） | 点关机无反应；两次关机 crashlog 显示 `Application stopped` 后 `_ctypes.so → _PyEval_EvalFrameDefault` SIGSEGV | `TMSG_POWERDOWN/TMSG_RESTART` 直接 Powerdown/Reboot 未先保存退出码；Logind 自持 shutdown delay inhibitor；`XBPython::~XBPython()` 退出阶段 `PyDict_Clear + Py_Finalize` 被遗留 ctypes 回调重入 | 补丁 115：先 `SetExitCode()` 再 Powerdown/Reboot、失败回退 Stop、移除自持 inhibitor 与死代码；补丁 116：退出阶段跳过主解释器 finalize | 待真机关机/重启复核（beta91 验收第 25 条） |
| P12（R230-3） | v5.4 唯一 FAIL：2 行 `CAMLCodec::OpenDecoder decoder timeout: 5s` 被判播放超时 | 该行是每次起播的正常配置日志，真实超时为 `CAMLCodec::GetPicture ... decoder timeout` | selftest v5.7 收窄匹配模式 | v5.7+ 不再误报 |
| P13（R231-1） | 「影片」根页 3 项点击无反应、crashlog 中 26/31 次 `Select` 无后续动作 | `MyVideoNav.xml` 的 `<onclick>Action(Info)</onclick>` 被 `CGUIWindowVideoBase::OnMessage` 无条件 return true 吞掉，虚拟目录无 VideoInfoTag 也不回退 `OnSelect` | 补丁 117 新增 `IsVideoNavigationItem()`，对虚拟根/父目录/分享/播放列表回退默认 `OnSelect` | 真机根页点击可进入 |
| P14（R231-2） | 虚拟根/文件夹旁显示空「已观看」与只有 `%` 的空百分比 | `Includes.xml` 用 `!String.IsEqual(...,0)` 判 visible，空字符串比较为真 | 改为有数值才显示 | 空标签消失 |
| P15（R231-3） | 21 种 `Default*.png` 缺失共 150 行 warning，列表无图标 | 皮肤未打包 Kodi 按名称查找的默认图标 | 补 33 个 128×128 `Default*.png`，更新 `verify-skin-clean.py` 白名单 | `kdk`/clean 门禁全过，图标显示 |
| P16（R232） | 3 类固定 debug 噪声：libinput `GetRepeat` ENOSYS 5 行、`sources.xml` 缺 programs/files/games 空节 3 行、JSONRPC 枚举告警 | 设备不支持 `EVIOCGREP`；默认 sources.xml 无空节；P02 同源 | 补丁 118 对 `ENOSYS/ENOTTY/EINVAL` 静默保留默认 500/33ms；`sources.xml` 补三个空节；selftest v5.9 增 JSONRPC debug 断言 | 重启后 0 error / 0 warning / 0 固定 debug |
| P17（R233-1） | 审计发现 `videodb://` 分类/年份/空根节点与视频版本条目点击仍被吞 | 补丁 117 把带合成 VideoInfoTag 的 `videodb://` 文件夹一律视为非导航 | 补丁 119 新增 `IsVideoInfoFolder()` 白名单，仅真实详情页保留 `OnItemInfo`，其余分类/版本回退 `OnSelect` | 21 补丁零 fuzz 应用，分类目录与视频版本可点 |
| P18（R233-2） | selftest v6.0 之前把用户主动关闭 TinyPPI 8099 误判 FAIL，截屏 `delete` 与 `delete[]` 不匹配 | 缺少用户主动关闭的 INFO 判定；`CScreenshotAML` 缓冲释放不匹配 | selftest v6.0 改 INFO；补丁 120 `delete` → `delete[]` | 审计与单测通过 |
| P19（R234） | 全量审计发现 3 处工程问题：R228 脚本漏登 lint 范围且缺末尾换行；`EmbyClient.cpp` `accessMoved` cppcheck inconclusive；FastVFS/Emby 变量遮蔽与恒真条件 | 新增文件未同步 `lint-scope.txt`；对 moved-from 字符串调用 `clear()`；局部命名遮蔽 | 补 `lint-scope.txt` 并格式化；改为 `outMessage.swap(m_fragments); m_fragments.clear();`；重命名遮蔽变量、合并重复分支、校准 21 补丁 hunk 行号；两轮全量复测 | `lint.sh -v` FAIL=0 SKIP=0；21 补丁零 fuzz；harness 68/42、单测 99/99、normal/ASan/TSan 全过 |
| P20（R235） | 实际运行 TinyPPI 2.7.6，8099 仍不可访问；旧 `.dune_web_default_v1` 标记令迁移直接返回 | 上部 2.13.1+ 已要求 Kodi 22；v1 标记存在且 `web_enabled=false` 时永久跳过开启 | 锁定上游 2.13.0（`1cf129f`，最后兼容 Kodi 21 版本）；重建两个 Dune 补丁（`0001-dune-coreelec21-ng-rebase.patch`、`0002-dune-web-dashboard-and-settings.patch`），保留 VS10 原生 Action/fail-closed、合成 DV 32600–32609、8099 `.dune_web_default_v2` 迁移；`package.mk` 安装前清空旧目录；`legacy-addons-stale-cleanup` 清理用户旧副本/旧 zip/旧备份；selftest v6.1 20m 核验 | 新鲜 2.13.0 tarball 两轮补丁应用 15 文件 0 `.rej/.orig`；Python stub 两轮 ALL OK；8099 实测 HTTP 200 |
| P21（R236-1） | 4Pro 硬件树/驱动复核；发现 mDNS 无广播、Kodi UPnP 默认关闭，DuneRemote「扫描局域网设备」在出厂默认状态下为空 | `AVAHI_DAEMON="no"` 使 Kodi 编译为无 Zeroconf；`_xbmc-jsonrpc-h._tcp` / `_xbmc-jsonrpc._tcp` 不发布 | 恢复 `AVAHI_DAEMON="yes"`，重编 Kodi 启用 Zeroconf，avahi-daemon 与 nss-mdns 随镜像启用；selftest v6.2 20n 只读核验 4Pro DTB 节点/Avahi/Kodi Zeroconf/9090 绑定 | beta91 安装树校验 `_xbmc-jsonrpc-h._tcp`、avahi-daemon、avahi.conf、nss-mdns 全 PASS；真机扫描待验 |
| P22（R236-2） | Android 17 手机上 DuneRemote 访问局域网被系统拦截 | `targetSdk=37` 需 `ACCESS_LOCAL_NETWORK` 运行时权限，App v1.3.11 及以前未声明未申请 | DuneRemote v1.3.12（App 侧，.versionCode 24）补 Manifest 声明与动态申请，副标题/文档同步 4Pro 与默认端口凭据口径 | App 侧构建交付；真机 Android 17 权限弹窗与扫描待验 |

## 三、构建侧问题与处置（beta91 WB 编译）

| 问题 | 处置 |
|---|---|
| `scripts/image release` 首次中断：`kodi-addon-tinyppi` 源码 `ghfast.top` 代理 404 | 从官方 `codeload.github.com` 下载 `1cf129fa` 归档，SHA256 `aa8dc61da686f1f6da91f6ec00228c661ef31f541a9f3db783c50f57aa685196` 与 `package.mk` 完全一致，缓存入 `sources/kodi-addon-tinyppi/`；未修改仓库包定义 |
| `AVAHI_DAEMON=no→yes` 需重建 Kodi 配置与根文件系统依赖 | 按 `docs/wb-followup-R236.md` §二删除旧 Kodi 解压目录与 `image/.stamps/kodi`、`.stamps/kodi`，预缓存 avahi 0.8（阿里云镜像，`060309d7...`）与 nss-mdns 0.15.1（官方 codeload，`2d1b8de2...`）并校验 SHA256 后完整 release + mkimage |

## 四、保留行为（非故障，真机须知）

- 9090 JSON-RPC TCP 默认仅监听 `127.0.0.1`（`services.esallinterfaces=false`），DuneRemote 自动回退 HTTP 轮询；如需 WebSocket 实时推送，在 Kodi「设置 → 服务 → 控制」手动开启（无认证，默认不放开）。
- WOL 需在 `config.ini` 显式 `wol=1` 且硬件支持，默认未开。
- 原厂蓝牙遥控需在 CoreELEC「设置 → 蓝牙」重新配对；红外接收器无 keymap（原厂遥控走蓝牙语音，不影响原厂使用）。
- LED 默认蓝灯常亮，无 Android 端多色呼吸灯逻辑。
- 8080 默认开启 + Basic Auth `kodi/kodi`；8099 默认开启且用户主动关闭会被尊重。

## 五、待真机闭环

beta91 六类真机验收见 `docs/wb-followup-R236.md` §四：系统与服务（avahi active / 20n）、DuneRemote v1.3.12 扫描与遥控、TinyPPI 2.13.0/8099 监控页、Emby/播放、原厂蓝牙遥控/关机/WOL、日志与残留。beta82 六项验收表见 `docs/fix/BETA82_六项真机验收表.md`。DuneRemote APK 按红线不在本仓库处理。
