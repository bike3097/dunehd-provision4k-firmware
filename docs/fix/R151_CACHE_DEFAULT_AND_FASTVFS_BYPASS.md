# R151 恢复 Kodi 默认缓存 + FastVFS 双重缓存自动旁路

对应版本：R151　日期：2026-12-18　范围：Kodi 补丁/默认配置/开机自愈/冒烟测试

## 一、变更原因

R145/R73 把 `filecache.buffermode` 默认关成 `3`（No buffer）并在每次开机强制收敛，解决了内置 FastVFS 与 Kodi `CFileCache` 叠两层的问题，但会误伤不用 Emby、主要看本地 NAS 的用户：

- SMB/NFS 本地 NAS 不会命中内置 FastVFS，Kodi 原生 `CFileCache` 本来是它的正常预读缓冲；
- 默认强制 `3` 会让 NAS 高码率片源失去预读，网络抖动时更容易卡；
- 「需要全局关缓存」应该是用户自己的选择，不应作为全固件的唯一默认值。

## 二、R151 策略

默认恢复 Kodi 原生远程缓存 `buffermode=4`（缓存所有远程/网络文件系统），同时把“防双重缓存”从全局开关改成 **按 URL 精确判断**。

| 场景 | URL 是否命中 FastVFS | 默认 Kodi 缓存 (4) 下实际行为 | 是否双层 |
|---|---|---|---|
| Emby 视频流 / HTTP(S) / DAV / WebDAV 视频 | 是 | `File::Open` 检测到双重缓存条件，清掉本次 `READ_CACHED`，不创建 `CFileCache`，直接走 FastVFS | 否 |
| SMB/NFS 本地 NAS | 否 | 不创建 FastVFS，正常创建 `CFileCache`（Kodi 原生远程缓存） | 否（FastVFS 不参与） |
| 本地文件 / 非视频 HTTP（海报、JSON、字幕） | 否 | 走 Kodi 原生路径，按用户设置决定；FastVFS 不参与 | 否 |
| 用户手动把 `buffermode` 改成 `3` | — | 全局关闭 Kodi 缓存；FastVFS 照常工作 | 否 |

说明：
- 自动旁路只影响当前 URL，**不修改用户的 `filecache.buffermode` 设置**；
- SMB/NFS 本地 NAS 的 Kodi 原生缓存保持启用（默认 `4`），不影响非 Emby 用户；
- 手动把 `buffermode` 改为 `3` 仍然有效，用于确实想全局关闭 Kodi 缓存的用户。

## 三、代码实现

### 1. Kodi 双重缓存检测（`kodi-101.50-builtin-fastvfs.patch` → `xbmc/filesystem/File.cpp`）

在 `CFile::Open()` 选择 `CFileCache` 之前：

1. 用 `CFastCurlFile::IsEligible(url)` 判断该 URL 是否会被内置 FastVFS 接管；
2. 按原逻辑计算 `useKodiCache`（包括调用方传入的 `READ_CACHED` 以及 `buffermode` 0/1/2/4 分支）；
3. 若 `useKodiCache && fastVfsEligible`，清掉 `READ_CACHED`，跳过 `CFileCache`，直接进入 `CFileFactory::CreateLoader(url)` 创建 `CFastCurlFile`；
4. 打一条 DEBUG 日志（URL 经 `CURL::GetRedacted()` 脱敏）：

```
File::Open - FastVFS eligible URL bypasses Kodi CFileCache to avoid double caching: <redacted-url>
```

保留原 `CFileCache` 类与其它调用方：
- CD 抓轨 `CDDARipJob` 的 `READ_CACHED`；
- `ShoutcastFile` 通过 `IOCTRL_SET_CACHE` 使用的缓存读取器；
- VFS 插件 API 的 `ADDON_READ_CACHED`；
- 用户在 `buffermode` 其它模式下对非 FastVFS 路径的缓存。

因此不需要删除 Kodi 核心 `CFileCache`，避免破坏 Kodi 上游功能。

### 2. 默认配置 / OTA 迁移（`cn-defaults-heal.py` + `guisettings.xml`）

- 镜像模板 `projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml`：`filecache.buffermode=4`，注释说明默认缓存给 NAS、FastVFS URL 由 `File::Open` 自动旁路、手动改 `3` 仍可全局关闭。
- `cn-defaults-heal.py`：
  - 删除 R145 的 `FORCED_ALWAYS` 强制项；
  - `DESIRED_R151={"filecache.buffermode":"4"}` 纳入 `DESIRED_ALL`，按 default-only 自愈（缺节点补 4，`default="true"` 回 4，用户显式非默认值不碰）；
  - 新增 `MARKER_R151_CACHE_DEFAULT` 一次性迁移标记：旧设备此前被 R145 强制写成 3，R151 第一次开机把已有 `3` 改成 `4`；写出标记后不再强改，用户之后手动改回 `3` 会被后续自愈保留；
  - 迁移只改 `filecache.buffermode` 的 `3 → 4`，不触碰其它设置。
- 说明位置：镜像配置注释、自愈脚本注释、本文件；Kodi 运行时日志可用上述 `bypasses Kodi CFileCache` 关键字确认优化触发。

## 四、验证

- `kodi-101.50-builtin-fastvfs.patch` 重新生成（11 文件、9986 行），对 base `edff117` + 新 FastVFS 补丁 + R149 Emby 补丁零 fuzz 应用，结果与审计源树一致。
- `File.cpp` 真实 Kodi 头 + 依赖头语法检查（`g++ 11.4 -std=c++17 -DTARGET_POSIX=1 -DTARGET_LINUX=1 -fsyntax-only`）：0 error；`-Wall -Wextra` 无新增告警。
- 引擎层 harness：宿主 `PASS=36 FAIL=0`；内置层 harness `PASS=26 FAIL=0`（新增 SMB/NFS 走原生、不进入 FastVFS 的断言）。
- 宿主 ASan/UBSan：引擎层 `PASS=36`、内置层 `PASS=26`，无 sanitizer 报告；aarch64 交叉 + qemu ASan/UBSan 同样 `PASS=36 / PASS=26`。
- `scripts/smoke-test-dune`：`PASS=249 FAIL=0 SKIP=112`（无构建产物，镜像级 112 项按预期 SKIP）；R143/R151 自愈测试覆盖默认 4、用户手改 1/3 保留、R145 旧 3 一次性迁回 4；静态断言补丁含 `File::Open` 旁路逻辑与默认值 4。
- `scripts/lint.sh -v`：`FAIL=0 SKIP=0`（Python 22 文件、Shell 55 文件、C/aarch64 ASan、kdk 3.4.0 全通过）。
- 未在本机重编整包镜像/真机实测；Kodi 整包链接与设备端 `File::Open - FastVFS eligible URL bypasses Kodi CFileCache` 日志需 WB 构建后验证。
