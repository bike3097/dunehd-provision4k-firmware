# beta72 构建回执（WB · R192–R208）

日期：2026-12-22
版本：`1.0.1R1beta72`
源码基线：`beb493d50c`（R208 docs；源码提交 `eca73a4e23`，R207 源码 `b1e5f268fc`）
皮肤：`2.0.0~rc164` · dune-control：`1.0.14` · FilteredMovies：`1.6.7` + 补丁 `0007` · Kodi 补丁：`101.50→102→103→104→105→106→107` · dune-selftest：`v5.2`
cache：`cache/cleanbuild-beta72-20261222-114027/`（关键日志归档 `docs/fix/logs/beta72/`）

## 一、拉取与清树

- GitHub 官方 IP SSH 快进合并 31 个提交（`a2ce07383b`→`beb493d50c`，R192–R208 + 各轮 docs），无分叉。
- 按 `docs/wb-followup-R207.md` 与 `docs/wb-followup-R208.md`：Kodi 补丁已到 107，beta71 的 kodi.bin 不可复用；FilteredMovies 新增 0007，skin rc164、dune-control 1.0.14 均需 clean 重装。
- 强清 Kodi 源码/build/stamp + skin rc153 + dune-control 1.0.10 + FilteredMovies + dune-features，确认旧 kodi.bin 删除后 clean build。

## 二、编译

| 步骤 | 结果 |
|---|---|
| release clean build | rc=0，13m45s；7 个 Kodi 补丁按序应用，EmbyLibrary.cpp / GUIBaseContainer.cpp 均 patching 成功，零 fuzz / rej / orig |
| kodi.bin | 11:54 新编（清理后），ABI 地址 `0x1287a28`→`0x1288cc0`，确认重编；含 107 的 `force_concert` / `force_not_concert` / `emby_rules.json` 字符串 |
| release 增量（改 release-notes 首行口径） | rc=0，kodi.bin 复用（11:54 未变），镜像内 release-notes 首行修正为 rc164/1.0.14 |
| mkimage（最终） | rc=0 |

修正：`release-notes-1.0.1R1beta72` 首行原为 R207 遗留的「rc163 / dune-control 1.0.13」，与 R208 实际 rc164/1.0.14 不符，已改首行并增量重编进镜像（正文第 24 行本已正确写 rc164/1.0.14，未动）。

## 三、安装树/镜像校验

- skin rc164、dune-control 1.0.14 版本对。
- `ops_tools.py`、`dune-skin-reset.service`、`dune-emby-writeback.timer`、`dune-settings-restore.service` 均在镜像。
- enable_service 落地软链（在 `/usr/lib/systemd/system/`）：`kodi.service.wants/dune-skin-reset.service`、`kodi.service.wants/dune-settings-restore.service`、`timers.target.wants/dune-emby-writeback.timer`。
- dune-skin-reset.service 关键行：`Before=kodi.service`、`ConditionPathExists=/storage/.dune-skin-reset.pending`、`ExecStart=-/usr/bin/python3 .../ops_tools.py --apply-skin-reset --storage-root /storage`。
- FilteredMovies 0007 代码入镜像（window_handler.py 含 `MFG.Presets`）；4 内置插件齐全；无 `__pycache__`。
- os-release / release-notes 均为 beta72；selftest 镜像内 v5.2 与源码一致。

## 四、构建后门禁（全绿）

| 门禁 | 结果 |
|---|---|
| test_p2.py（R208） | 11/11 OK |
| compile_check_all | 23/23（101.50→102→105→106→107 五补丁零 fuzz，44 受检文件） |
| run_tests | PASS=99 FAIL=0 |
| compile_check_dvl5 | 2/2 |
| fastvfs | PASS=42 FAIL=0 |
| lint.sh -v ×2 | FAIL=0 SKIP=0（host + cross ASan 各 8 组） |
| asan-aarch64 ×2 | PASS 8 组参数 |
| smoke-test-dune | PASS=434 FAIL=0 SKIP=29 |
| verify-kdk --strict | 0/0/0 PASS |
| verify-skin-clean | PASS（include 58 / media 117 / P1-6 空态统一） |
| skin_button_contract | PASS 78 checks |
| skin_audit | 全部通过（focus 203 项失败 0） |
| ABI 门禁 | PASS（self-test 三态通过） |

smoke 较 beta71（414）增 20 条，为 R192–R208 新增断言；SKIP 29 为镜像级正常保留项。

## 五、产物与发布

| 项 | 值 |
|---|---|
| tar | `9f1f0fc4d22bbf5ff4f4118af1982976f696e33d6395e96274a9a81f7fae6302` |
| img.gz | `0ae977008c747a197c0ec176c4c11652b33b1aa9a6e0066ba2a52fc276c46016` |
| dune-selftest.txt (v5.2) | `fa2d0ae5e661462fece8061cf2537539395238fea93724d0be790432b954893d` |

站点 `/workspace/firmware-site/`：beta72 下载区/SHA、标题/版本徽章/日期、日志路径版本标注、selftest v5.2 SHA 与文件名全部更新；对外更新日志新增 beta72 段（用户视角、去 AI 味、不写编译测试内容），beta71 归档；真机矩阵新增第 20 条（19→20 条）。index.html / log-paths.html 已重生成：beta72 下载链接 4 处、beta71 旧链接 0、旧 selftest SHA 0、新 SHA 2 处。

## 六、DuneRemote（按红线不处理）

R208 交接第 5 项 DuneRemote 1.3.8 APK 的构建/签名/分发属 APK 范畴，用户红线「只搞固件、不搞 APK」，本轮不构建、不搬运、不分发 APK；仅记录交接文档中开发侧离线产物信息（Release SHA `639c9248…`）。如需纳入，另行授权。

## 七、待用户真机验收

真机 20 条，重点第 20 条：电视直播入口、系统运维诊断包（脱敏/600/不含 session）、FastVFS 与清缓存、存储/USB/录像删除边界、SMB/NFS 挂载与失败回滚、仅清皮肤设置备份与 pending 生效、典雅银/中国红主题、Emby 无变化开机不全量重写、DuneRemote 截屏与 PVR 预约；同时回归 R198–R207。日志脱敏后回传（去 token / 密码 / api_key / 签名 URL / emby_session.json）。

## 八、后期优化清单（本轮未改代码，待后续版本）

> 以下为已知问题与未实现项，来源为真机反馈与 R208 交接文档。本轮 beta72 不改动代码、不重编镜像、不影响已发布产物与 SHA；仅登记入回执，供后续版本排期。

### 8.1 音量 OSD 显示 dB 负值，期望 0–100 线性百分比

- **现象**：真机按遥控音量键弹出的音量条（`DialogVolumeBar`，窗口 10104）显示 dB 数值（形如 `-6.0 dB`）并带负号；静音时为最低 dB。期望与蓝光机一致，显示 `0–100` 线性刻度，`0` 为静音，不出现负号。
- **定位结论（已查源码，本轮未改）**：
  - 皮肤 `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVolumeBar.xml` 第 11 行直接绑定 `<label>$INFO[Player.Volume]</label>`。
  - Kodi 21 上游 `xbmc/GUIInfoManager.cpp` 中 `Player.Volume` 对应 `PLAYER_VOLUME`，返回值格式固定为 `%2.1f` dB（源码注释原文：`The current player volume with the format %2.1f dB`）；skin 引擎内 `volume` 仅映射该 infolabel，无百分比变体。
  - 负号来自 dB 刻度本身（满音量 0 dB，往下为负），不是皮肤写死的符号；仅改皮肤 label 无法得到准确线性百分比。
- **期望口径**：`0` = 静音，`100` = 满音量，中间线性整数，不显示 `dB` 与负号。
- **后期方案（需单独排期，含 clean build + 全门禁 + 冒烟，beta72 不实施）**：
  1. 首选：Kodi 侧新增一个返回百分比的 infolabel（如 `Player.VolumePercent`，取 `g_application.GetVolume()*100` 取整），皮肤 `DialogVolumeBar.xml` 改用它；属固件源码范畴，可随后续版本做 Kodi 补丁重编。
  2. 备选：直接改 `PLAYER_VOLUME` 分支返回百分比——皮肤/插件可能依赖 dB 语义，影响面大，不优先。
  3. 不采用：皮肤层用字符串截取把 dB 换算成百分比（`$INFO` 无法做 dB→线性换算，结果不准）。
- **状态**：列入后期优化；beta72 镜像、SHA、站点、更新日志均不受影响，无需重编。
- **验收口径**：改后真机按音量键，OSD 显示 `0–100`，`0` 为静音、无负号；同时回归 R198–R208 与 20 条真机矩阵。

### 8.2 其余后期优化项（承接 R208 交接，未在本轮实现）

| 项 | 归属 | 说明 |
|---|---|---|
| DuneRemote 1.3.8 APK 构建/签名/分发 | APK | 用户红线「只搞固件、不搞 APK」，需另行授权 |
| OTA / 更新说明模块 | P2 | CoreELEC-settings 模块边界待源码确认（R208 §四） |
| 保留影库配置的恢复出厂 | P2 | 待排期（R208 §四） |
| HDMI-CEC、休眠定时、家长锁/儿童模式 | P2 | 待排期（R208 §四） |
| FilteredMovies 海报墙密度 | P2 | 待排期（R208 §四） |
| DuneRemote 字幕文件推送、全键盘输入 | P2 | 待排期（R208 §四） |
| 站点归档升级为整目录打包 | 文档 | R191 遗留建议，便于独立复跑校验 |

---

> 本回执为构建事实记录，重要决策请经专业人员核验；固件为 beta 版，稳定后再发布 1.0.1R1。
