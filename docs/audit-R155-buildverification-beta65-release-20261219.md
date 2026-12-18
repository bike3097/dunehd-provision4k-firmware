# R155 构建机独立复核与 beta65 发布回执（2026-12-19）

日期：2026-12-19
执行方：WB 构建机（有完整 CoreELEC ARM 构建产物）
基线：`coreelec-21-cpm` HEAD `9de355ab65`（R155 门禁加固）；版本 `1.0.1R1beta65`
上游依据：`docs/wb-handoff-R153-known-issues.md`（R153–R155 更新版）、`docs/audit-R154-R155-beta65-followup.md`

## 1. 本轮定位

远端审计方（R155）在无构建产物的环境下把 P0-2 的镜像级/编译级验证列为"WB 自报、本机未独立复核"。本轮在构建机上把这批项**独立闭环**，并完成用户授权的重编、门禁、冒烟、提交推送与上线发布全流程。

## 2. P0-2 构建机独立复核（本轮核心）

| 项 | 结果 | 证据 |
|---|---|---|
| 权威基线零 fuzz 应用两补丁 | ✅ rej=0，零 fuzz | `patch -p1 --fuzz=0 --batch`，FastVFS + Emby 两补丁 |
| 双补丁 fresh 源码编译检查 | ✅ **16/16 通过，exit 0** | `bash tools/emby-r146/compile_check_all.sh`，日志 `/workspace/compile-check-all-R155-20261219.log` |
| R155 0/0 假通过防护 | ✅ 受检 C/C++ 跳过/0 编译即失败 | 代码审计 `classify()` 区分 + smoke 34b 正反用例 |
| kodi.bin 符号/SONAME | ✅ Emby 清密、缓存旁路、emby:// 特征齐；`DT_NEEDED libsqlite3.so.0` | readelf/strings/nm（beta58 故障未复现） |
| guisettings v2 | ✅ 24 个根直接子 `<setting>` | ET 解析 |

## 3. 代码审计（R155 改动）

- `compile_check.py`：`classify()` 区分"非 C/C++ 跳过"与"受检 C/C++ 阻塞跳过"，`compiled==0` 直接失败，返回码逻辑正确。
- `compile_check_all.sh`：传绝对路径 build-dir（规避上轮相对路径导致的 0/0 假通过陷阱）、`--outdir "$TMP/obj"` 隔离产物、零 fuzz、校验 `.rej/.orig`、双补丁都传参。shellcheck 通过。
- `smoke-test-dune`：R155 全部为**收紧断言**（新增 compile_check_all 契约 + 34b 拒绝 0/0 回归），无放宽/绕过。
- 结论：R155 是可信的门禁加固，无新确定性缺陷，本轮未改功能代码。

## 4. 重编与门禁

- 重编：`scripts/image release` 327/327 步 DONE、RC=0、零 error；`scripts/image mkimage` RC=0。日志 `cache/BUILD-BETA65-R155-20261219.log`、`cache/MKIMAGE-BETA65-R155-20261219.log`。
- 因 R155 不改镜像内容，kodi.bin 未重编（时间戳仍 06:26），符合预期。
- lint：`FAIL=0 SKIP=1`（SKIP 为 ant/JAVA 环境）。
- smoke（重编后）：`PASS=367 FAIL=0 SKIP=30`（30 条均为平台不可执行项，非失败；含 R155 新增 34b）。
- 双包 SHA256 校验 OK。

## 5. beta65 双包

| 包 | 大小 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta65.tar` | 268574720 | `99c7fd51a57b510525f59b163dbea28b6fde235c10ea245e6044e8ec3fd6deb2` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta65-Generic.img.gz` | 245236791 | `3f816e3a34424ee75612c00e242d4100c237440c1b83eb82b3a992e47dc8221b` |

## 6. 上线发布（workbuddy.host）

- 站点目录 `/workspace/firmware-site/` 为实时映射目录、非 git 仓库。
- 更新：`DuneHD-ProVision4K-更新日志.md`（头部+版本口径+beta65 发布说明+交付表双包）、`build.py`（12 处 beta63→beta65，下载链接/SHA/标题/页脚）、复制 beta65 双包+sha256、`python3 build.py` 重新生成 index.html/log-paths.html。
- 发布前备份：`/workspace/cache/site-pre-beta65-20261219_065334/`。
- 线上回读校验：

| 校验 | 结果 |
|---|---|
| index.html HTTP / md5 | 200 / `2677f50b…` 本地线上逐字节一致 |
| 线上版本标记 | beta65 到位（beta63 及更早作为历史归档保留，正常） |
| log-paths.html HTTP | 200 |
| 线上 tar 流式 SHA256 | `99c7fd51…` ✅ 与期望一致 |
| 线上 img.gz 流式 SHA256 | `3f816e3a…` ✅ 与期望一致 |

站点地址：`https://a306768c82f888957.app.workbuddy.host/?sharecode=VJLRPHHBVY`

## 7. 提交与推送

- 本轮代码仓库无功能改动（R155 已在 HEAD）；本回执文档作为构建机复核证据单独提交。
- GitHub 已到 `9de355ab65`；Gitee（origin）由 `dfd9fccba4` 推送至 `9de355ab65`，三处 HEAD 一致。
- 令牌内联使用、输出脱敏、配置无残留。

## 8. 未闭环（真机，构建机无法覆盖）

P0-1 设备无法进桌面需以 beta65 新日志重新定性（旧 `boot-1.log` 内核号指向 beta58/R142 窗口）；P0-3/4/5 的 R152 默认配置/OTA/开关机/待机、原生 Emby 全链路、FastVFS 真实内容/弱网/长播仍需真机验收；P1-1 运行期日志脱敏扫描。这些不改变本轮构建机与发布闭环的结论，但版本签收需以真机结果为准。

> 本回执所有"通过"均指本机/线上实际执行的命令输出，未虚报真机验证。
