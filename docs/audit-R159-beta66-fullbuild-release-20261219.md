# beta66 全量重编 · R156–R159 入产物 · 门禁与审计回执（2026-12-19）

## 0. 执行依据

- 唯一执行入口：`docs/wb-handoff-consolidated-R159.md`（R145–R159 整合版）
- 拉取前 HEAD：`b91a898758`（R156 脚本）；拉取后 HEAD：`cdff8a9363`（R157/R158/R159 修复 + 整合交接文档）
- 版本边界（文档 §0.2）：beta65 只含 R149–R154，R156/R157/R158/R159 **必须重编下一版镜像**才能真机验收 → 本轮升 beta66

## 1. 阶段执行结果

| 文档阶段 | 动作 | 结果 |
|---|---|---|
| Phase 0 基线冻结 | `lint.sh -v` / `smoke-test-dune` | lint **FAIL=0 SKIP=1**；smoke **PASS=378 FAIL=0 SKIP=30**（R156-R159 新增断言全 PASS） |
| Phase 1 构建 | `make clean` + `scripts/image release` + `mkimage` | release **327/327 DONE、0 FAILED、RC=0**（耗时 52 分钟）；mkimage **RC=0** |
| P0-02 证据归档 | R158/R159 补丁痕迹、compile_check、符号、双包 SHA | 全部归档（见 §2） |
| Phase 2 门禁单测 | compile_check_all + 三套 harness | 16/16、36/36、26/26、54/54 全过 |
| Phase 5 P1 评估 | P1-01~P1-13 逐项 | 本机可闭环项已闭环；上游/真机项如实记录风险接受 |

## 2. P0-02 构建证据（构建机独立复核）

### 2.1 补丁在真实构建日志生效
```
261186:[R158] service-CoreELEC-Settings-wizard.xml: SSH/SMB 单选按钮对齐补丁成功
261187:[R159] dbus_bluez.py: 已修复
261188:[R159] dbus_obex.py: 已修复
261189:[R159] oe.py: 已修复
261190:[R159] connman.py: 已修复
261191:[R159] system.py: 已修复
```
- `[R158][WARN]` / `[R159][WARN]`：**0 条**（符合文档要求）
- 权威 Kodi 基线 tar 未被 make clean 删除（sources 保留），两补丁零 fuzz 应用，rej=0

### 2.2 编译检查
- `compile_check_all.sh`：**16/16 通过，exit 0**，无 0/0 假通过、无 rej

### 2.3 镜像关键产物校验
- kodi.bin：`DT_NEEDED libsqlite3.so.0`（R142 修复在位）✓；FastVFS/Emby 动态符号 52 个
- kodi.bin 特征串：`emby://play/`、`removed stored Emby password from settings`、`bypasses Kodi CFileCache`、`FastVFS:` 全部 ✓
- os-release：`VERSION="1.0.1R1beta66"`；release-notes 版本行正确

### 2.4 双包 SHA256（重编后）
| 产物 | SHA256 | 大小 |
|---|---|---|
| 升级包 `...beta66.tar` | `8b0a7ae20c60aed1fb4343817833737674d0e5dcba06f70558923aeb3308ff6b` | 268431360 |
| 固件包 `...beta66-Generic.img.gz` | `2e52ce82de9ab887797badf5a402d96e88e1d08f18cfbe86740b43e9f0a76e30` | 245167679 |

### 2.5 构建期无害告警（已核实，非缺陷）
- `groff: fatal error: cannot load 'DESC' ...`：gettext host 工具生成 man 页的附属步骤，`if...then groff && ...; fi` 结构吞掉失败，gettext 已 DONE
- `librpc/idl/*.idl: error: ...`：samba pidl 的信息性输出，samba 在 `[249/327] [DONE]`
- 均非阻断，整体 RC=0

## 3. R156–R159 修复入镜像逐项核验

| 轮次 | 修复 | 入产物证据 |
|---|---|---|
| R156 | 皮肤 rc139 + dune-control 1.0.7 | skin changelog `2.0.0~rc139 (2026-12-19) R156`；Home.xml 72 处窗口属性引用；dune-control `version="1.0.7"` + 中英文 changelog + default.py 5 处 flock/setProperty |
| R157 | SSH 标记 / rollback / dv-tune | sshd-default-on.sh 1 处 `sshd.default-created`；dv-tune.sh 3 处 dry-run 偏好保存；dune-rollback.sh `ensure_conf`×3 + `exit $?`×1 |
| R157 | kodi-tmpfs-log 路径 | **本设备未打包该包**（构建日志无记录、image 无文件、设备配置无引用，仅 release-notes 提及）；源码修改正确但当前镜像无此产物——正常，非缺陷 |
| R158 | 向导 SSH/SMB 对齐 | image 内 wizard XML 1406 含 `font13_title` + `textcolor white` |
| R159 | dbus reply 形参 | 从 image 内 `dbus_bluez.pyc` 反编译：`RequestPasskey` 参数 `(self, device, reply)` ✓ |

## 4. 门禁与单测汇总

| 检查 | 结果 |
|---|---|
| lint.sh -v | FAIL=0 SKIP=1（aarch64 交叉 ASan 工具链缺失） |
| smoke-test-dune（重编后） | PASS=378 FAIL=0 SKIP=30 |
| compile_check_all.sh | 16/16 exit 0 |
| FastVFS 独立 harness | PASS=36 FAIL=0 |
| FastVFS 内置层 harness | PASS=26 FAIL=0 |
| Emby 离线单测 | PASS=54 FAIL=0 |

## 5. P1 项处理与风险接受（Phase 5）

- **P1-05（构建机门禁环境缺口）**：本机已配齐 curl 8.5.0、compile_commands、rapidjson、builder 用户；compile_check_all 16/16、harness 全过。仅 aarch64 交叉 ASan 因工具链缺失 SKIP=1（预期内）。
- **P1-01（Emby token 日志泄漏）**：smoke 已含静态断言（kodi.bin 不含 token 拼 URL 模板、含脱敏标记）；运行期扫描仍需真机播放日志。
- **P1-03/P1-04（第三方静态告警）**：tinyxml2/CurlBuffer 告警属上游语义，按文档"不为清告警破坏缓存逻辑"原则保留。
- **P1-08~P1-13（上游问题）**：avs_multi `gw`（本地配置已 disable AVSP_LONG_CABAC 规避）、VIN/V4L2（VIN not set）、dvb-latest 无 SHA（上游 git 依赖，补 SHA 需拉源码算哈希，风险高不盲改）、libbluray 警告、X10.6 HLS 补丁——均为上游/真机范畴，本机如实记录，等上游修复与真机回归。
- **P1-06/P1-07/P1-13（R157 残留）**：kodi-data-ram 在线 SQLite 同步、dovi-loader 双模块加载、SSH 升级首启恢复——需真机确认，本版未盲改（与文档一致）。

## 6. 未覆盖 / 待真机

- P0-01 设备启动/黑屏定性：旧 `boot-1.log` 指向 beta58/R142，不能作为新版回归证据；需 beta66 新日志。
- P0-03 默认配置/OTA/开关机/待机；P0-04 R156 快速操作长稳；P0-05 R157/R158/R159 专项；P0-06/P0-07 Emby/FastVFS 全链路与安全。
- 构建机只做静态/离线/镜像校验，不替代真机签收。

## 7. 产物与日志路径

- 构建日志：`cache/BUILD-BETA66-20261219.log`、`cache/MKIMAGE-BETA66-20261219.log`、`cache/CLEAN-BETA66-20261219.log`
- 门禁日志：`/workspace/lint-R159-20261219.log`、`/workspace/smoke-R159-20261219.log`、`/workspace/smoke-beta66-20261219.log`、`/workspace/compile-check-all-beta66-20261219.log`、`/workspace/harness-{standalone,builtin,emby}-beta66.log`
- 双包：`target/Dune-HD-Pro-Vision-4K_1.0.1R1beta66.*`

> 本回执为构建机侧执行证据归档；真机签收以 beta66 上机结果为准。
