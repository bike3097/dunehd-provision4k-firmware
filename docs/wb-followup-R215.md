# WB 交接与构建回执：beta76 合入 R215（Emby FastVFS 单层缓存 + 黑边扫描重复会话 + 日志降噪）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
目标版本：`1.0.1R1beta76`（Kodi 补丁 109→110；FilteredMovies 1.6.7 补丁 0007→0008；皮肤 rc166 / dune-control 1.0.14 不变；dune-selftest 保持 v5.3 内容更新）  
关联：`docs/fix/R215_beta75_playback_fix.md`、`docs/wb-followup-R214.md`

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R215 + beta76 发布说明）。
2. **必须重编 kodi.bin**（Kodi 补丁序列新增 `kodi-110-r215-emby-fastvfs-playback.patch`）和 **FilteredMovies**（新增 `0008-filteredmovies-r215-selector-default-focus.patch`）；建议 clean 增量后确认安装树：
   - `kodi.bin` 含 `CEmbyFile::IsFastVFS()` 相关逻辑/字符串（R215 新补丁已应用到干净基线并编译）；ABI 门禁 `verify-kodi-bin.py` 应继续 PASS（补丁 110 不改 Kodi 公开 ABI，但需按既有流程复核）。
   - `/usr/share/kodi/addons/plugin.video.filteredmovies/resources/skins/Default/1080i/Custom_1112_MediaSelect.xml` 的 `<defaultcontrol>` 为 `10`。
   - 镜像内 `release-notes-1.0.1R1beta76` 含 R215；`/etc/os-release` 的 `CUSTOM_VERSION=1.0.1R1beta76`。
3. 构建后门禁（预期全部 0 fail）：
   ```bash
   bash scripts/smoke-test-dune        # 新增 R215 断言；FAIL=0
   bash scripts/lint.sh -v             # FAIL=0
   bash scripts/verify-kdk --strict    # 0/0/0
   bash tools/emby-r146/compile_check_all.sh   # 八补丁零 fuzz 应用 + 全量编译检查 rc=0（需构建目录/基线 tar）
   ```
   注意 `smoke-test-dune` 的 R209/R211 发布 tag 断言已同步为 `DUNE_RELEASE_TAG="1.0.1R1beta76"`，并保留 beta75 发布说明文件 `release-notes-1.0.1R1beta75` 供历史回归检查。
4. 发布站按既有 R213 部署流程发布 beta76 更新日志（本版重点：Emby ISO 双层缓存回归修复、MKV 双 FastVFS 会话/reset 修复、Emby/chapter/focus 日志降噪）。
5. DuneRemote 本轮无新日志、无改动：沿用已交付的 `DuneRemote v1.3.10`（versionCode 22，修复杜比视界 0.0 行显示，APK 由用户自行提交 GitHub Release）。

## 二、真机验收

1. 升级 beta76 后启动：确认 `HDMI EDID(disp_cap) 14 行`、`Loaded 12 TTF`、无 `ProbeResolutions failed`；`/storage/.kodi/userdata/disp_cap` 不残留 R214 兜底。
2. 播放 Emby ISO（F1 等 UHD ISO）：日志应出现 `CDVDInputStreamBluray::OpenStream - skip Bluray ISO cache: FastVFS already buffers source` 和 `ISO direct-range mode active`；不得出现 `enable Bluray ISO cache`、`CBlurayIsoCache::Start`、`CBlurayIsoCache::LogStats`。
3. 播放 Emby MKV（X战警等）：同 URL 只应出现一次 `FastVFS: opened`；不应再有第二条 `FastVFS: opened` 与来自黑边扫描的多次 `worker reset`；观察 1 分钟以上是否仍出现 `OutputPicture - timeout waiting for buffer`。
4. 日志降噪验收：无 `Create - unsupported protocol(emby)`，无 `CreateLoader - unsupported protocol(chapter)`，无 `Control 100 in window 13001 has been asked to focus, but it can't`；`skipping ISO/UDF active-area scan` 每次 ISO 播放最多 1 条（应改为 `skipping Emby/FastVFS active-area scan` 仅 1 条；ISO 分支仍显示 ISO 跳过日志 1 条）。
5. 重点复测 `CAMLCodec::GetPicture decoder timeout`（beta75 在 22:00:25 出现 `elf:[6866ms]`）：去掉 `CBlurayIsoCache` 后观察是否消失；若仍复现，回传完整 `kodi.log`、播放结束后立即采集的 `dmesg`、以及操作时序（是否切音轨 TrueHD→AC3、字幕、章节）。
6. 可选清理：删除 `/storage/.kodi/addons/plugin.video.filteredmovies`（旧 1.6.3），消除系统 1.6.7 与用户旧版并存 warning。

## 三、回执栏

| 项 | 内容 |
|---|---|
| 源码提交 | 见 `git log` R215 提交（Kodi 补丁 110 + FilteredMovies 0008 + selftest/smoke/options/release-notes/文档） |
| 本地门禁 | （见交付回复：smoke / lint / verify-kdk / 补丁零 fuzz / 0008 XML 测试） |
| 构建机/时间 | （WB 填） |
| beta76 镜像 SHA-256 | （WB 填） |
| 真机验收 | （WB/用户填） |

## 五、WB 构建回填（2026-12-23，beta80 合入，暂不发布）

> R215 补丁 110 在 `EmbyFile.cpp:161` 误用 `XFILE::CFastCurlFile`（全局命名空间）导致 `compile_check_all` 33/34，R220 已修复为 `CFastCurlFile*` 并加 smoke 回归断言；修复后 9 补丁零 fuzz、34/34 通过，kodi.bin 符号 `_ZNK5XFILE9CEmbyFile9IsFastVFSEv` 确认编入。
> 完整构建事实见 `docs/fix/BETA80_WB_BUILD_RECEIPT.md` 与 `docs/fix/R220_extra_audit_and_fix.md`。

- beta80 增量编译（6 包重装）rc=0，mkimage rc=0；安装树 `dune-selftest v5.3` SHA `5ab89889...02588`，FilteredMovies `defaultcontrol=10`，R215/R218 关键字符串命中，ABI `PersistSettings=0x1288cf0` PASS。
- 门禁：`ci-local.sh` 11/11 PASS，`smoke-test-dune` PASS=443 FAIL=0 SKIP=29，`lint.sh -v` FAIL=0 SKIP=0，两遍 × 10 项全家桶复测 20/20 全绿。
- **未发布、未推送**（按用户要求「最后增量编译暂不发布」）；真机验收仍待用户执行（§二）。

## 四、限制说明

- 本机无完整 CoreELEC 交叉构建树，未重编 beta76 镜像；Kodi 补丁 110 已对 `baseline 108+dovi+109` 源码树做零 fuzz patch 应用验证，但完整 C++ 语法/ABI 需 WB `compile_check_all.sh` 与构建机确认。
- beta75 真机日志中唯一未完全闭环的播放错误是 `CAMLCodec::GetPicture decoder timeout - elf:[6866ms]`；它与 `CBlurayIsoCache` 双层缓存 churn 和音频切换后的 1 次 FastVFS worker reset 同时出现，R215 先消掉确定性的双层缓存/重复会话问题，是否彻底消失需 beta76 真机复测，不能预先虚报已修复。
- TV EDID 自检显示接收端不支持 DV（`The Rx don't support DolbyVision`）且 HDR 静态元数据为 0，故 beta75 当前为 1080p60 SDR 输出；这不是固件异常，DV/HDR 输出能力取决于显示端。
