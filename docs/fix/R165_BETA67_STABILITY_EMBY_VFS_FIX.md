# R165 beta67 补充日志诊断、应急处理与原生 Emby VFS 修复

日期：2026-12-19
分支：`coreelec-21-cpm`
基线：`ca346784b4`（R164）
受影响版本：`1.0.1R1beta67`（GCC 14.2.0 + LTO/IPA-ICF 构建产物；**仍禁止继续分发**）
目标版本：`1.0.1R1beta68`（WB clean build，包含 R164 + R165）

---

## 一、结论先行

用户反馈“容易卡、而且会中断”，补充的 `kodi.log` / `kodi.old.log` 与真机复现确认是**两个相互独立的问题**，不是同一个根因：

1. **播放蓝光 ISO 时崩溃/中断（beta67 构建产物缺陷）**：`CDVDInputStreamBluray::GetState` 被 GCC IPA-ICF 错折叠到 `CDVDInputStreamNavigator::GetState`，调用后进入坏函数并 SIGSEGV。`kodi.log` 中出现 24 次 `CDVDInputStreamBluray::GetState: Failed to serialize Bluray state`，随后线程 `T:5245` 崩溃；crashlog 回溯落到 `0x5eb274`（`CDVDInputStreamNavigator::GetState`）。这是 R164 已定位的 beta67 LTO/ICF 缺陷的另一个爆炸点，**只能靠 beta68 clean build 禁 LTO/IPA-ICF 根治**。
2. **Emby 同步极慢、反复刷日志（原生 Emby VFS 源码缺陷）**：`CEmbyFile::Exists/Stat` 原实现会 `Open(url)` → `ResolvePlaybackUrl` → 打开 HTTP 视频流。Kodi 视频库开启 `videolibrary.dateadded=1` 时，每次同步对 230 部电影逐个调用 `CFileUtils::GetModificationDate` → `CFile::Stat`，于是每部片都联网解析播放地址并探测视频流。上传日志单次启动就有 108 次 `EmbyService: resolved playback`、15 次 `Open - error probing input format`，同步接近 10 分钟仍未完成。本轮已在源码修复该缺陷。
3. **不要用 `advancedsettings.xml` 的 `<videolibrary><dateadded>0</dateadded>` 规避**：真机验证该配置会触发 beta67 另一条 ICF 崩溃链（`std::string::_M_assign` ← `CFileItem::operator=`，位于视频探测/扫描线程），22:23–22:30 约每分钟崩溃一次。该文件已从真机删除，WB 也不得把它当作规避方案。
4. **beta67 真机已部署临时应急二进制 `fixed2`**：仅对 4 个 `GetState` 入口做 ARM `return false` 补丁，不修改 `/flash`，升级 beta68 后 `autostart.sh` 按 MD5 自动跳过。`fixed2` 在没有 `advancedsettings.xml` 的情况下连续运行 11 分钟以上未再崩溃（期间被外部 `systemctl stop kodi` 停止后已重新拉起）；但**蓝光 ISO 实际播放/停止、Emby 同步完成时长、长时间稳定性仍需 beta68 真机验收**。`fixed2` 会让蓝光状态序列化返回 false（蓝光播放状态/续播记录不可用），只作应急。

> 本机（vm）没有 ARM 交叉工具链与 Kodi 构建目录，不能重编 `kodi.bin`/生成 beta68。本轮完成了源码修复、离线门禁回归与真机应急恢复；beta68 必须由 WB 在构建机 clean build。

---

## 二、日志与真机证据

### 2.1 上传日志

- `kodi.log` / `kodi.old.log`（2026-12-19 22:07 上传）：
  - `EmbyService: resolved playback ...` 共 108 次；
  - `Open - error probing input format` 共 15 次；
  - `virtual bool CDVDInputStreamBluray::GetState(std::string&): Failed to serialize Bluray state` 共 24 次（集中在 22:03 蓝光 ISO 播放期间）。
- 旧 crashlog（`kodi_crashlog_20261219204033.log`、`20261219213736.log`、`20261219215410.log` 等）与 `kodi_crash.log`：
  - 栈顶反复进入 `0x5eb274`，符号化为 `CDVDInputStreamNavigator::GetState`，但调用方是 `CDVDInputStreamBluray::GetState`；
  - 与 R164 已确认的 ICF 别名组一致：`DVDStateSerializer::DVDStateToXML` / `CBlurayStateSerializer::BlurayStateToXML` / `CDVDInputStreamNavigator::GetState` 被合并到同一地址 `0x5eb274`。
- 真机 22:23 / 22:27 / 22:30 三次 crashlog（`kodi_crashlog_20261219222350.log`、`...222720.log`、`...223059.log`）：
  - 均由 `advancedsettings.xml` 的 `dateadded=0` 诱发，栈回溯 `std::string::_M_assign` ← `CFileItem::operator=` ← `0x01c6eb00`（堆地址，栈已损坏），线程为视频探测/扫描线程；
  - 日志中出现 `CDVDVideoCodecFFmpeg::Open() Using codec: HEVC`、`Open - error probing input format, emby://play/...`（线程 T:6649），说明该配置把扫描路径导向了另一组 beta67 ICF 坏函数。

### 2.2 beta67 关键地址与应急二进制 `fixed2`

- 原版 beta67：`kodi.bin` MD5 `70d6080f470193527b26588b9f2519db`，大小 23,189,960 bytes，GCC 14.2.0，ARM32 LE ET_EXEC，ELF LOAD vaddr=`0x8000` / offset=0（文件偏移 = vaddr − 0x8000）。
- `fixed2`：在原版基础上把以下 4 个入口的前 8 字节改为 ARM `mov r0,#0; bx lr`（`00 00 a0 e3 1e ff 2f e1`），强制 `GetState(std::string&)` 返回 `false`：
  - `0x615740` `CDVDInputStreamBluray::GetState`（文件偏移 `0x60d740`）
  - `0x6157f8` `_ZThn608_N21CDVDInputStreamBluray8GetState`（`0x60d7f8`）
  - `0x5eb274` `CDVDInputStreamNavigator::GetState`（`0x5e3274`）
  - `0x5eb358` `_ZThn608_N24CDVDInputStreamNavigator8GetState`（`0x5e3358`）
- `fixed2` MD5：`2bbd50d21da95fe90b6e0c88b467f290`（`fixed1` 为 `792b85b5350aa52b31c56807ecc0cd8e`）。
- 真机部署位置：
  - `/storage/.r164/kodi-beta67-orig.bin`（原版备份）
  - `/storage/.r164/kodi-beta67-fixed2.bin`（应急补丁，已 `chmod 755`）
  - `/storage/.config/autostart.sh` 在检测到 `/usr/lib/kodi/kodi.bin` MD5 仍为 beta67 时 bind-mount `fixed2` 和 `wizard-fixed.xml`；beta68 后 MD5 不匹配自动跳过。
  - bind-mount 后 `/usr/lib/kodi/kodi.bin` MD5 = `2bbd50d21da95fe90b6e0c88b467f290`，实测与 `fixed2` 一致。
- `fixed2` 只处理 `GetState` 组，**不修复** R164 列出的其他 ICF 别名：`CWakeOnAccess::SaveToXML` ↔ `SaveMACDiscoveryResult` @`0xdebdfc`、`CMediaSourceSettings::Save(string const&)` ↔ `Save()` @`0xc21e3c`、`CFavouritesService::Persist` ↔ `Save(CFileItemList const&)` @`0xa01088`。因此 beta67 仍可能在其他路径触发坏函数，beta68 必须 clean build。

### 2.3 真机运行观察

- 22:31:04（删除 `advancedsettings.xml` 后）启动：PID 7504，至 22:42:06 被外部命令 `cp MyVideos131.db ... && systemctl stop kodi` 停止前，连续运行约 11 分钟，`NRestarts=0`、无新 crashlog、`Failed to serialize Bluray state` 0 次、`CDVDVideoCodecFFmpeg::Open` 0 次。
- 停止时旧版 `kodi.sh` 仍出现约 90 秒的 systemd 停止超时（旧脚本无 gdb 看门狗，属于 R164 已在源码修复、beta67 尚未包含的问题）；22:43:36 已重新启动 Kodi（`/usr/lib/kodi/kodi.sh` PID 7957、`kodi.bin` PID 7963，`kodi.service active`，仍挂载 `fixed2`）。
- beta67 上 Emby 同步仍会触发大量 `resolved playback`（因为 `fixed2` 只修 `GetState`，没有修 `CEmbyFile::Exists/Stat`）；重启后日志仍可见 1–3 秒一次的 resolved playback。**这是预期的未修复状态，需 beta68 验证。**

---

## 三、本轮源码修复

### 3.1 原生 Emby VFS：`Exists/Stat` 改为纯本地路径分类

文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（修改 `xbmc/filesystem/Emby/EmbyFile.cpp` 新增 hunk，`@@ -0,0 +1,332 @@`）

- 新增匿名命名空间辅助：
  - `enum class EmbyVfsKind { INVALID, FILE, DIRECTORY }`
  - `ClassifyEmbyPath(const CURL&)`：只解析 URL 字符串，不访问网络、不解析 PlaybackInfo、不打开 HTTP 流。支持：
    - `emby://play/<id>` / `emby://play/<id>.iso` → `FILE`（去掉大小写无关的 `.iso` 后缀，id 不能为空）
    - `emby://image/<id>/<Type>.jpg?...` → `FILE`（忽略 `?` 后查询串，`<id>`/`<Type>` 经 `CURL::Decode`，类型可带扩展名）
    - `emby://series` / `emby://series/<id>` → `DIRECTORY`
    - 其他 / 空路径 → `INVALID`
- `CEmbyFile::Exists(url)`：改为 `return ClassifyEmbyPath(url) != EmbyVfsKind::INVALID;`，不再 `Open(url)`/`Close()`。
- `CEmbyFile::Stat(url, buffer)`：
  - 清零 `struct __stat64`，`ClassifyEmbyPath` 为 `INVALID` 返回 -1；
  - `st_size = 0`；
  - `DIRECTORY` → `S_IFDIR | S_IREAD | S_IEXEC`；`FILE` → `S_IFREG | S_IREAD`；
  - 不再 `Open`、`GetLength`、`ResolvePlaybackUrl` 或持有 `m_file`/`m_image`。
- 预期效果：视频库 `GetModificationDate`/缩略图缓存/清理路径的 `Exists`/`Stat` 不再触发联网解析和流探测；Emby 同步不再对 230 部电影逐个打开视频流，`resolved playback` 应只在实际播放/取流时出现。

### 3.2 回归门禁

文件：`scripts/smoke-test-dune`

在“原生 Emby 补丁断言”中新增 R165 断言：
- 提取补丁新增的 `EmbyFile.cpp`，断言 `Exists`/`Stat` 含 `ClassifyEmbyPath(url)`，且不含 `Open(`、`ResolvePlaybackUrl`、`GetLength(`、`m_file`、`m_image`；
- 断言 `Stat` 区分 `S_IFDIR`/`S_IFREG`；
- 断言 `ClassifyEmbyPath` 含 `play`/`image`/`series`/`CURL::Decode`/`EndsWithNoCase`，且不含 `ResolvePlaybackUrl`/`m_file`/`m_image`/`CCurlFile`。

---

## 四、本轮验证结果（如实记录）

| 验证项 | 结果 |
|---|---|
| `git apply --check --include='xbmc/filesystem/Emby/EmbyFile.cpp' ...kodi-102-native-emby.patch` | PASS |
| 宿主 g++ (C++17, `-Wall -Wextra -Werror`) 提取 `ClassifyEmbyPath` + 模拟 `Exists/Stat` 小测 | PASS（合法 play/ISO/image/series、空/非法路径、S_IFREG/S_IFDIR 均符合预期） |
| `bash -n scripts/smoke-test-dune` | PASS |
| `bash scripts/smoke-test-dune` 全量 | PASS=282，FAIL=0，SKIP=112（SKIP 为缺少构建镜像/kodi.bin 的镜像级判据，**不算 PASS**） |
| 真机 `fixed2` 观察 | 约 11 分钟无崩溃，无新 crashlog，`Failed to serialize Bluray state` 0；随后被外部命令 stop 并已重启；蓝光 ISO 实际播放/停止与长时间稳定性尚未验证 |
| beta68 clean build / 完整工具链 / 真机 UI 验收 | 未执行（本机无 ARM 交叉工具链与镜像构建环境，必须由 WB 完成） |

---

## 五、遗留风险与 WB 必须处理的事项

1. **beta67 停止分发**：即便有 `fixed2` 应急，beta67 仍存在其他 ICF 别名与旧 `kodi.sh` 停止超时问题；网站应下线/替换 beta67，通知已刷用户按 R164/R165 应急方案或等待 beta68。
2. **beta68 clean build**：按 `docs/R164_NEXT_ROUND_EXECUTION.md` 执行，Kodi 必须彻底清理构建目录并禁用 LTO + IPA-ICF（`PKG_KODI_USE_LTO=""`、`-fno-lto -fno-ipa-icf`），确保 R165 新 Emby 补丁进入 `kodi.bin`，`build.done` 后跑 `verify-kodi-bin.py` 确认 `GetState` / `CPeripheral` 及其余别名组不再被合并。详见 `docs/R165_WB_NEXT_ROUND.md`。
3. **真机验收 Emby 同步**：beta68 上确认 230 部电影库同步期间 `EmbyService: resolved playback` 不再逐片出现、同步耗时明显下降；同时验证 Emby 浏览、封面图、详情、播放、ISO、STRM 302、后台通知仍正常（因为 `Exists/Stat` 语义从“打开流成功”改为“路径分类”）。
4. **真机验收蓝光 ISO**：完整播放/暂停/停止/续播，确认无 `Failed to serialize Bluray state`、无 crashlog；注意 `fixed2` 只是应急 `return false`，beta68 禁 ICF 后应恢复真正状态序列化。
5. **旧 `kodi.sh` 90 秒停止超时**：beta67 未包含 R164 的 gdb 看门狗与 EDID 恢复脚本；beta68 必须确认打包进 R164 新版 `/usr/lib/kodi/kodi.sh` 和 `/usr/lib/kodi/aml-wait-for-dispcap.sh`，真机验证关机/重启/崩溃自恢复不再卡 90 秒。
6. **`advancedsettings.xml` 禁止 `dateadded=0`**：该配置在 beta67 诱发 `CFileItem::operator=` 崩溃；beta68 虽已禁 ICF，也不建议把 `dateadded=0` 作为默认配置或规避手段。
7. **应急文件仅在本机真机**：`/storage/.r164/*` 与 `/storage/.config/autostart.sh` 是用户真机临时状态，不在固件仓库中，也不应打进 beta68 镜像。
