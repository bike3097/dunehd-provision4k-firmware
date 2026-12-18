# WB 待测试与修复清单：R145 内置 FastVFS 2.2.0 / 默认关闭 Kodi 文件缓存

> 交接对象：WorkBuddy（构建机 + 真机验证）
> 基准提交：`coreelec-21-cpm` 分支 `630d204e60`（2026-12-18）
> 范围：`kodi-101.50-builtin-fastvfs.patch`、`cn-defaults-heal.py`、默认 `guisettings.xml`、FastVFS 工具链
> 说明：本机（无 CoreELEC 交叉工具链、无真机）只完成了静态检查、独立 harness 与冒烟断言；**以下 P0 项必须由 WB 在构建机和真机补验，发现问题直接修复并提交**。

---

## 一、先拉代码并跑基线门禁

```bash
cd /workspace/repos/beta23-src   # WB 构建机仓库路径，按实际调整
git fetch origin coreelec-21-cpm
git checkout coreelec-21-cpm
git pull --ff-only
git log -1 --oneline              # 应包含 630d204e60 或更新提交

bash scripts/lint.sh -v
bash scripts/smoke-test-dune
bash scripts/ci-local.sh
```

验收：
- `lint.sh`：`FAIL=0`（aarch64 ASan 工具链缺失允许 SKIP）。
- `smoke-test-dune`：`FAIL=0`；本机无镜像产物时 `SKIP=105`，**构建机有 `build.*/.../image` 或 `target/*.tar` 后必须让镜像级检查实际执行，不允许只看 SKIP**。
- `ci-local.sh`：`FAIL=0`；`fastvfs-harness` 不得因为 libcurl < 7.83 长期 SKIP，见 P0-2。

---

## 二、P0 必须完成：构建、运行与核心回归

### P0-1 完整交叉编译与补丁应用

- [ ] 确认 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch` 能在干净 Kodi 源码（`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`）上无 fuzz 应用；若 package 源码升级，同步重贴补丁。
- [ ] 完整重编 Kodi 包与固件镜像，不允许只做单文件编译。重点检查：
  - `FastCurlFile.cpp`、`StreamFast/CurlBuffer.cpp`、`StreamFast/FastVFSCompat.cpp`、`StreamFast/tinyxml2.cpp` 全部进入编译并链接进 `kodi.bin`；
  - libcurl 8.6.0 的 `curl_easy_header` / `CURLH_HEADER` / `CURLHE_OK` 可用，链接无未定义符号；
  - 无 `-Werror` 导致的编译失败，无 `CURLOPT_VERBOSE` / OpenSSL 头文件混用问题。
- [ ] 用真实编译参数复跑：

```bash
python3 tools/fastvfs-p2/compile_check.py \
  --build-dir <build.*/build/kodi-*/.armv8a-*> \
  --kodi-src   <同目录 kodi 源码>
```

> 若编译报 Kodi 21.3 API 差异（`CURL` 构造、`CFile`/`IFile` 签名、日志宏、`CServiceBroker` 接口），在补丁中修正并保持本文第四节约束；不要为了过编译删除安全脱敏、可写转发或 Range 能力。

验收：构建日志 0 error；镜像内存在 `kodi.bin`，`nm -D`/`strings` 可见 `FastVFS:` 与 `CFastCurlFile` 相关符号，`/usr/share/kodi/config/guisettings.xml` 含 `<setting id="filecache.buffermode" value="3"/>`。

### P0-2 FastVFS 独立 harness 实跑（不能 SKIP）

本机系统 libcurl 7.81 不满足 `curl_easy_header`（>=7.83）；构建机需用 host 侧 libcurl >= 7.83 或静态 libcurl 8.6.0 指定编译：

```bash
CURL_CFLAGS="-I<curl>=7.83/include" \
CURL_LIBS="<curl>=7.83/lib/libcurl.a -lz -lzstd -lbrotlidec -lbrotlicommon -lssl -lcrypto" \
bash tools/fastvfs-harness/build_and_run.sh
```

验收：输出 `PASS=14 FAIL=0`（覆盖 206 Range + Seek、302、无 Range 降级、慢速流）。若失败，修复 `CurlBuffer` 生成器或 harness，不要把失败当 SKIP。

### P0-3 真机验证“内置 FastVFS 实际接管”

测试前记录设备信息、固件版本、`/storage/.kodi/addons/vfs.stream.fast/` 是否仍存在。

- 卸载或停用旧 `vfs.stream.fast` 插件跑一轮；**再保留旧插件启用跑一轮**，确认播放视频时命中内置实现而非旧插件（`FileFactory` 判定位于 VFS 插件遍历之前）。
- 打开 Kodi debug 日志，播放一段 Emby 上的 STRM→302→ISO 原盘，检查 `/storage/.kodi/temp/kodi.log`：
  - 出现 `FastVFS:` 日志（如 `Media type from URL ext=... is_video=1 is_iso=1`、redirect、Open/Read 等）；
  - 视频请求不再由 `vfs.stream.fast` 插件处理；
  - Emby API、图片、字幕、插件仓库等非视频请求仍走原 `CCurlFile`，不被接管；
  - **整个日志中不得出现 `api_key=` 明文、`Authorization:`/`Cookie:` 值、带账号密码的 URL**；如出现，按安全缺陷立即修复。
- 关闭/卸载旧插件后重复上面流程；确认无插件也能正常播放（内置能力完整）。

验收：两种插件状态下 ISO 起播正常且内置 FastVFS 接管证据明确；敏感信息 0 泄露。

### P0-4 STRM 302 ISO 播放、Seek 与缓存核心回归

在用户实际 Emby + 302/网盘直链场景测试（至少准备 1 个 ISO 原盘、1 个 MKV/MP4）：

- [ ] Emby 客户端选择 STRM 影片 → 302 跳转 → 起播成功；记录首次起播耗时。
- [ ] ISO 播放：进入 `/BDMV/`、`/VIDEO_TS/` 目录、选择正片、切换章节、全局 Seek 到前/中/后段、暂停/继续。
- [ ] MKV/MP4：起播、Seek、跨集连续播放、暂停后继续。
- [ ] 无 Range 服务器或 302 无后缀直链：能正常播放/降级，不误报可 Seek、不卡死。
- [ ] 弱网/短时断流：恢复后能续播或明确报错，不无限卡进度条。
- [ ] 同时播放时观察设备内存：缓存上限约 100MB LRU + 100MB 预读，不得持续增长或 OOM；播放结束/切集后内存可回收。
- [ ] 连续播放 2 小时以上或 5 集以上：无死机、无 Kodi 崩溃、无界面卡死；记录 `/storage/.kodi/temp/kodi.log` 中 ERROR/WARNING。

### P0-5 Kodi 文件缓存关闭：刷机与 OTA 双路径

代码落点：
- 刷机：`projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml` → 构建期 `xml_merge.py` → 镜像 `/usr/share/kodi/config/guisettings.xml`。
- OTA：`cn-defaults-heal.py` 的 `FORCED_ALWAYS`，由 `skin-selfheal.service`（`Before=kodi.service`）每次开机执行，覆盖 `/storage/.kodi/userdata/guisettings.xml`、`/storage/.kodi.FAILED/userdata/guisettings.xml`、`/storage/.kodi-data.persist/config/guisettings.xml`。

测试矩阵：

| 场景 | 初始状态 | 期望结果 |
|---|---|---|
| 全新刷机 | 无 `/storage` 旧配置 | `/storage/.kodi/userdata/guisettings.xml` 中 `filecache.buffermode=3` |
| OTA 升级 | 旧 `guisettings.xml` 中 `buffermode=4` | 开机后（Kodi 启动前）被改为 `3` |
| OTA 升级 | 旧值 `1` | 改为 `3` |
| OTA 升级 | 旧文件无 `<filecache>` 节点 | 自动插入 `filecache.buffermode=3` |
| 用户在 GUI 手动改回其他值后重启 | 已为 `3` → 改为 `1` | 下次开机仍强制回 `3`（本需求明确要求，不属于回归） |
| `.kodi.FAILED` / `.kodi-data.persist` 残留副本 | 旧值非 3 | 同样收敛为 `3` |

验收命令（设备 SSH）：
```bash
grep -n "filecache.buffermode" /storage/.kodi/userdata/guisettings.xml
grep -n "cn-defaults-heal.py completed" /storage/.kodi/temp/skin-selfheal.log 2>/dev/null || true
```
同时确认 `skin-selfheal.service` 在 `kodi.service` 之前运行，开机后 Kodi 实际读到 3。

---

## 三、P1 回归与体验测试

- [ ] ISO 虚拟路径：`/BDMV/`、`/VIDEO_TS/`、`/AACS/`、`/CERTIFICATE/` 读取正常；非对齐 Seek 不触发重复下载、Curl 42 误报、崩溃。
- [ ] 延迟关闭复用（1500ms）：切集/返回 ISO 目录快速重开同一 URL 不再重建连接卡顿；超过 1500ms 后连接正确关闭。
- [ ] 403/404/5xx 响应：HTML 错误体不得进入 RingBuffer/LRU 缓存；错误能正确传递给 Kodi，不出现“bad file size”或伪装成可播。
- [ ] 可写/删除/重命名接口：WebDAV/HTTP 写删改路径不回归（或按设计回退原生 `CCurlFile`）；至少验证普通 SMB/WebDAV 写入不受影响。
- [ ] 非视频 http 请求（Emby `/emby/...`、海报、字幕、JSON、插件 zip）无额外延迟、无缓存占用。
- [ ] UI 回归：设置菜单、皮肤、无异常空白对话框（历史 800x200 空白块/“否”问题不得复现）。
- [ ] 日志量：半小时播放后 `kodi.log` 不因 FastVFS debug 日志膨胀到影响 `/tmp` 或卡顿；必要时调整日志级别。

---

## 四、修复边界（不得违反的契约）

WB 修复构建/运行问题时必须保持以下口径：

1. **不是改 Kodi `CFileCache`/`filecache.cpp`**：是在 `CFileFactory` 前分流到原生 `CFastCurlFile`，仅接管符合条件视频 URL；其他 VFS 保持原逻辑。
2. **内置默认开启、无 UI 开关**：不新增插件依赖、不要求安装 `vfs.stream.fast` 插件、不改用插件实现；老插件若存在也不能先于内置接管视频。
3. **缓存全部在内存**：无磁盘缓存路径；不要为测试临时打开磁盘缓存后忘记回退。
4. **安全**：`CURLOPT_VERBOSE=0`、URL/日志脱敏（去掉 query/api_key 与 `user:pass@`）不能删除或降级。
5. **`filecache.buffermode=3` 强制项不可删**：OTA/刷机都必须自动生效，不能改成“仅首次迁移”或“尊重用户手改”；这是用户明确要求。
6. **不扩大范围**：本轮只修 R145 FastVFS 与 buffermode 相关问题，不顺手改皮肤/播放器/Q 其他模块；如需改动其他模块单独提交。

---

## 五、P2 可后续项（不阻塞本轮）

- `P3-1` 代理 / HTTP2 目前硬编码：`m_use_kodi_proxy=false`、`m_enable_http2=true`。如真机代理场景有需求，后续走 `advancedsettings.xml` 配置，不在本轮随意改默认值。
- 性能对比：记录内置 FastVFS 与旧 `vfs.stream.fast` 插件在相同 ISO 上的起播耗时、Seek 延迟、CPU/内存占用；如明显劣化，作为 P1 bug 修复。
- `scripts/smoke-test-dune` 的镜像级 105 项 SKIP 在构建机需跑实，结果附在提交说明中。

---

## 六、发现问题的处理与回报

发现问题时直接在 `coreelec-21-cpm` 提交修复，要求：

- 每个修复单独 commit，信息写明 `fix(fastvfs): ...` 或 `fix(kodi): ...`；
- 附：构建命令与结果（error 数）、`smoke-test-dune` 结果、`fastvfs-harness` 的 `PASS/FAIL`、真机测试记录；
- 若为真机问题，附脱敏后的 `kodi.log` 关键片段（**先确认不含 `api_key`/Cookie/账号密码**）、复现步骤、期望/实际结果；
- 若涉及行为变更，先更新 `docs/audit-builtin-fastvfs-2.2.0.md` 或本文档对应条目。

**完成标准**：第二节 P0 全部勾选并有证据；第三节 P1 无未解释失败；修复合入 `coreelec-21-cpm` 并推送后，回复本清单勾选结果与 commit 列表。