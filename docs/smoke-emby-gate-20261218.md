# smoke 第 35 段：原生 Emby 镜像级门禁（R147 §3.1 / §3.5）

日期：2026-12-18
改动文件：`scripts/smoke-test-dune`（纯新增第 35 段，171 行，0 删除）

## 背景

`docs/wb-handoff-R147-native-emby.md` §3.1 指出原门禁的能力缺口：第 34 节 24 条断言全是
"补丁里存在某字符串"，能挡回归、挡不住"字符串在、逻辑错"。§3.5 另指出日志安全缺自动断言。

本段把门禁从**补丁文本级**推进到**镜像产物级**：对编译出的 `kodi.bin` 和镜像默认配置做断言。
沿用第 31 节（R142 SQLite soname）的镜像级判据范式：无产物时走 `bng`（SKIP），不计入失败。

## 判据来源（全部为真实源码确认，非猜测）

源码树：`build.DuneHD-Amlogic-ng.arm-21/build/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1/xbmc/`
（已应用 R146 + R147 补丁）。下列字面量均先在源码 grep 出来，再在镜像二进制上复核。

| 断言 | 字面量 | 源码出处 |
|---|---|---|
| Emby 后台服务类 | `CEmbyService` | `filesystem/Emby/EmbyService.h:26` |
| 原生 VFS 协议前缀 | `emby://` | `filesystem/Emby/EmbyFile.cpp:81`、`EmbyLibrary.cpp:63` |
| Emby 认证头 | `X-Emby-Authorization` | `filesystem/Emby/EmbyClient.cpp:438` |
| Emby token 头 | `X-Emby-Token` | `EmbyClient.cpp:442`、`EmbyFile.cpp:165` |
| Emby token 头（兼容） | `X-MediaBrowser-Token` | `EmbyClient.cpp:443`、`EmbyFile.cpp:166` |
| 设置键名 | `emby.password` | `settings/Settings.h:110`（`SETTING_EMBY_PASSWORD`） |
| 播放解析日志 | `EmbyService: resolved playback for {} ({})` | `filesystem/Emby/EmbyService.cpp:539` |
| FastVFS 未回退 | `FastVFS: Media type from URL ext=` | `filesystem/StreamFast/CurlBuffer.cpp:283` |
| R147 启动清密 | `removed stored Emby password from settings` | `filesystem/Emby/EmbyService.cpp:131` |
| URL 日志脱敏标记 | `***@` | `filesystem/StreamFast/FastVFSCompat.h:53`（另 `FastVFSCompat.cpp:39`、`CurlBuffer.cpp:48`） |

`api_key=` 字面量见下方"如实报告的发现"，**未**写成断言。

## 覆盖内容

### 35a Emby 关键符号（7 条）
字符串在二进制里 = 相关逻辑真的编进去了。beta63 手工做过，本段固化进 smoke。

### 35b FastVFS 未回退（1 条）
R145 内置 FastVFS 的特征串必须仍在**同一个** `kodi.bin` 里。

### 35c 安装后配置断言（1 条，XML 解析）
镜像内两个文件语义不同，判据分开：

- `usr/share/kodi/config/guisettings.xml`（**模板**）：开机时被 `kodi-config` 复制成
  `/storage/.kodi/userdata/guisettings.xml`（`packages/mediacenter/kodi/scripts/kodi-config:41-43`），
  所以里面**绝不能**预置 `emby.password` 的值（任何非空值都算明文）。
- `usr/share/kodi/system/settings/settings.xml`（**设置项定义表**）：键名 `emby.password`
  **必须存在**（否则 `CServiceBroker` 取不到这个 setting），但 `<default>` 与内联 `value`
  **必须为空** —— 非空默认值等于出厂就带一份密码。

当前镜像实测：模板里 `emby` 出现 0 次；定义表里 `emby.password` 的 `<default></default>` 为空。

### 35d OTA 升级后清密（静态可检部分，2 条）
- `kodi.bin` 含 `removed stored Emby password from settings` → 启动清理路径已编入。
  R147 的实现落在 `CEmbyService::Start()` 里调 `ClearStoredPassword()`（`EmbyService.cpp:243`）。
- 开机自愈脚本 `cn-defaults-heal.py` 不触碰 `emby.password`。该脚本每次开机前跑，
  OTA 保留 `/storage` 时同样生效，若它写回明文则前面的清理会被抵消。

### 35e 日志安全静态断言（2 条）
- **负向**：二进制不含 `X-Emby-Token=` / `X-MediaBrowser-Token=` / `X-Emby-Authorization=`
  （把 token 拼进 URL query 的模板）。源码已确认这三处只作 HTTP 头使用，从不拼 URL。
- **正向**：二进制含 `***@`，即 FastVFS 的 URL 脱敏代码在。

## 如实报告的发现：`api_key=` 确实把 token 拼进了 URL query

任务书要求"断言不含 `api_key=` 明文模板"，但**源码里确实存在这种写法**，因此没有写成
"必须缺失"的假断言：

- `filesystem/Emby/EmbyClient.cpp:404`（`BuildStreamUrl`）：
  `url += "&api_key=" + CURL::Encode(m_session.accessToken);`
- `filesystem/Emby/EmbyService.cpp:527`（同源直链补 token）：
  `url += "api_key=" + CURL::Encode(session.accessToken);`

即 accessToken 会以 query 参数形式出现在播放 URL 里。已实测镜像 `kodi.bin` 含 `api_key=`。

现有防线：

- `EmbyService.cpp:523` 有 `SameOrigin(url, session.serverUrl)` 守卫，外部 STRM/302 目标拿不到 token。
- FastVFS 日志路径会截断 `?query`（`FastVFSCompat.h:44`、`CurlBuffer.cpp:38-48`），
  并把 `user:pass@` 换成 `***@`；Emby 视频流统一走 FastVFS
  （`FileFactory.cpp:94` → `CFastCurlFile::IsEligible` → `IsEmbyVideoEndpoint` 命中
  `/videos/.../stream`，`FastCurlFile.cpp:178-187`）。

**残留风险**：若播放 URL 落到非 FastVFS 的 `CCurlFile`，Kodi 自己的
`CURL::GetRedacted()`（`URL.cpp:618` → `:475`）只遮 `user:pass@`、**不截 query**，
token 仍可能进 `kodi.log`。静态只能确认脱敏代码在，是否真泄漏需真机抓日志复核。

## 仍需真机验证的部分

静态门禁覆盖不到、必须在真机做的：

1. **OTA 后密码清理实测**（handoff §1.4）：
   写明文 → OTA 升级 → 开机 → `grep emby.password /storage/.kodi/userdata/guisettings.xml`
   必须为空。本段只能证明清理路径编进了二进制，证明不了运行期真的清干净。
2. **登录后不落明文**（handoff §1.5 表 7 行）：登录成功后再 grep 必须为空或不存在。
3. **日志无 token 泄漏**：真机播放后抓 `kodi.log`，确认 URL query 里没有 accessToken。
   重点验证上面"残留风险"里提到的非 FastVFS 路径。
4. `emby://` → FastVFS 的组合链路（handoff §3.7）：`emby://play/x.iso` → PlaybackInfo →
   302 → FastVFS 需要 mock server 才能测。
5. `emby.password` 在**已升级老设备**上的存量清理效果（beta62/beta63 写过的明文）。

## 验证方式

- 真实产物：`bash scripts/smoke-test-dune` → 第 35 段 13 条全 PASS，
  汇总 `PASS=365 FAIL=0 SKIP=30`（FAIL 与改动前一致，未引入新 FAIL）。
- 无产物（临时根目录，无 build 目录 + 无 `target/*.tar` → `BUILD_OK=0`）：
  第 35 段 6 组全部显示 `[SKIP]`，不产生 FAIL。
- **断言确实能失败**：在临时目录搭一个 `BUILD_OK=1` 的假镜像，
  故意塞入 `X-Emby-Token=leaked`、模板 `emby.password value="PLAINTEXT_SECRET"`、
  `settings.xml` 里 `<default>PLAINTEXT_DEFAULT</default>`、
  自愈脚本里写 `{"emby.password": "PLAINTEXT"}`、且 `kodi.bin` 换成不含任何 Emby 符号的假文件。
  结果：35a/35b/35d/35e 全部 `[FAIL]`，35c `[FAIL]` 并带上具体断言原因
  （`guisettings 模板预置了 emby.password 明文: emby.password='PLAINTEXT_SECRET'`）。
  验证完临时目录已删除，仓库未被污染。

镜像内 `kodi.bin` 真实路径用 `find` 定位（不写死），实测为
`$IMG/system/usr/lib/kodi/kodi.bin`。字符串提取优先用宿主 `strings -a`，
宿主没有 `strings` 时回退到 python 正则提取可打印串。
