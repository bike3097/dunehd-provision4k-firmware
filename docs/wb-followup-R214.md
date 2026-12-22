# WB 交接与构建回执：beta75 合入 R214（无 EDID 字体兜底 + DuneRemote v1.3.9）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
目标版本：`1.0.1R1beta75`（在 R212 基础上追加 R214；Kodi 补丁/皮肤/插件不变，无需重编 kodi.bin）  
关联：`docs/fix/R214_playback_log_fix.md`、`docs/wb-followup-R212.md`

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R212 + R213 文档 + R214 脚本）。
2. 增量构建 beta75；确认安装树内 `aml-wait-for-dispcap.sh` 含 `FALLBACK_MARK`/`FALLBACK_CAP`/`USERDISPCAP`，`kodi.sh` 的 EDID 恢复监听含 `FALLBACK_MARK` 清理；dune-selftest 为含 R214 检查的 v5.3；`release-notes-1.0.1R1beta75` 含 R214 条目。
3. 构建后门禁：
   ```bash
   bash scripts/smoke-test-dune        # 预期 FAIL=0，新增 R214 检查 PASS
   bash scripts/lint.sh -v             # FAIL=0
   bash scripts/verify-kdk --strict    # 0/0/0
   ```
4. 发布站：沿用 `docs/wb-followup-R213.md` 的部署清单；beta75 更新日志补上 R214 无 EDID 字体兜底说明。
5. DuneRemote：助手已产出 `DuneRemote/apk/DuneRemote-v1.3.9.apk`（SHA-256 `6628a3ca356ea9eb4a2c22df47c961c629b3e6441a5ec7cc139bf52f3fac82c7`），按既有约定由用户自行提交 GitHub Release，不自动推送。

## 二、真机验收

1. 电视/功放连接正常（`hpd_state=1`、`disp_cap` 非空）升级 beta75：启动日志应有 `Loaded 12 TTF`，无 `ProbeResolutions failed`；`/storage/.kodi/userdata/disp_cap` 不应残留 R214 兜底（若之前手动测试写入过需删除）。
2. 电视未开场景：冷启动 90s 后自动写 `userdata/disp_cap=1080p60hz`，Kodi 正常加载字体（不再 0 TTF/0Hz）；之后打开电视，kodi.sh 自动删除兜底并重启 Kodi 切回真实 EDID。
3. 真实 EDID 下复测 ISO/MKV 各 3 分钟，确认 `CAMLCodec::GetPicture timeout`、`force-cleared stuck FLAG_TOGGLE_FRAME`、`vsync stalled`、截图花屏不再出现；如仍存在，回传新 `kodi.log`、dmesg、selftest 包。
4. 检查 MKV 是否仍有两路 FastVFS 会话（115 直链 + 192.168.1.9:5211 代理）及 5211 tail_fail；如存在，排查 Emby 播放地址/代理配置。
5. DuneRemote v1.3.9：播放 H265 影片监控页显示 `AM-H265 · 硬解`；Kodi 未开 9090 时 `dune-remote.log` 不再反复出现 ConnectException 堆栈。

## 三、回执栏

| 项 | 内容 |
|---|---|
| 源码提交 | 见 `git log` R214 提交（脚本 + 自检 + smoke + 文档） |
| DuneRemote 产物 | `DuneRemote/apk/DuneRemote-v1.3.9.apk`，2,287,436 字节，SHA-256 `6628a3ca356ea9eb4a2c22df47c961c629b3e6441a5ec7cc139bf52f3fac82c7` |
| 本地门禁 | sh -n/mock 功能测试通过；smoke-test-dune PASS=320 FAIL=0 SKIP=113；lint.sh -v FAIL=0 SKIP=1；verify-kdk --strict 0/0/0；DuneRemote 73/73、Detekt 0、Lint 0、Release 构建通过 |
| 构建机/时间 | （WB 填） |
| beta75 镜像 SHA-256 | （WB 填） |
| 真机验收 | （WB/用户填） |

## 四、限制说明

- 本机无完整 CoreELEC 构建树，未重编 beta75 镜像；真机 beta74 仅做了临时 `userdata/disp_cap` 验证（12 TTF 恢复），真实 EDID 恢复后的自动清除与 ISO/MKV 解码超时是否消失需升级 beta75 后复测。
- DuneRemote 无 git 仓库，APK 已构建并签名，发布流程仍按用户红线由用户自行提交 GitHub Release。

## 五、WB 构建回填（2026-12-22，beta75）

> 完整构建事实见 `docs/fix/BETA75_WB_BUILD_RECEIPT.md`。

- 增量编译 beta75：确认安装树 `aml-wait-for-dispcap.sh` 含 FALLBACK_MARK 5 处（R214 无 EDID 兜底）；dune-selftest v5.3 含 `disp_cap 兜底 R214` 检查 2 处（SHA `0d839cfb...48275`）；release-notes-1.0.1R1beta75 含 R214 条目。
- 门禁：smoke-test-dune PASS=438 FAIL=0 SKIP=29（R214 断言纳入）；lint.sh -v FAIL=0 SKIP=0 ×2；verify-kdk --strict 0/0/0；compile_check_all rc=0；ABI PASS `0x12887d8`。
- 镜像 tar `af9bad1a...d0ea` / img.gz `8db9208d...8d01`；站点/更新日志/矩阵（23 条）beta75 同步完成。
- **DuneRemote v1.3.9 APK 未处理**：按用户红线「只搞固件、不搞 APK」，由用户自行提交 GitHub Release；本回执不代表 APK 已发布。
- 真机验收待用户执行（§二）：无 EDID 字体兜底、EDID 恢复自动清除、真实 EDID 下 ISO/MKV 解码、MKV 两路 FastVFS 排查、DuneRemote 监控页。
