# R171–R174 beta68 增量编译与发布回执（WB）

日期：2026-12-20
仓库分支：`coreelec-21-cpm`
对外版本：`1.0.1R1beta68`（版本单点未升，R171–R174 均为 beta68 基础上的功能/修复迭代）
执行方式：清理受影响包（kodi + dune-control + dune-features）后增量编译，其余包复用构建缓存。

## 一、本轮纳入的变更

从 GitHub 快进合并 4 个提交（无分叉）：

| 提交 | 内容 |
|---|---|
| `ff0e815c0d` | R171 Vivid+ SDR 画质增强（dune-control 升 1.0.8，vxp-engine 新增 vivid_max 入口） |
| `7734c817fb` | R172 Emby 窗口冲突修复 + 日志降噪（selftest 升 5.1） |
| `9602de1ccb` | R173 Emby ISO 路径识别修复（STRM/签名 URL 补 `.iso` 后缀） |
| `8ec9865bbe` | R174 播放日志增强（格式/容器/ISO 标记 + FFmpeg 实际探测格式 INFO 级） |

## 二、补丁行号修正（本轮关键修复）

R172 与 R174 提交里的 `kodi-102-native-emby.patch` 存在 hunk 行号/上下文错误，直接用会导致构建在 `[085/327] JsonSchemaBuilder:host` 失败（R172）或产生 `.orig` 备份令 compile_check 门禁失败（R174）。本轮修正两处 hunk 头：

- `ApplicationSkinHandling.cpp`：`@@ -377,6 +377,20 @@` → `@@ -324,5 +324,19 @@`，上下文改用真实的 `if (id == WINDOW_INVALID || GetWindow(windowId)) {`，逻辑不变（同名 C++ 窗口静默跳过，真冲突仍报错）。
- `DVDDemuxFFmpeg.cpp`：`@@ -450,9 +450,9 @@` → `@@ -456,9 +456,9 @@`（消除 offset 6 产生的 `.orig`）。

验证：干净源码按 FastVFS → Emby 顺序应用，零 FAILED、零 offset、零 fuzz、零 rej/orig；R172/R173/R174 功能字符串全部到位。

## 三、构建

- 命令：`runuser -u builder -- sh -c "cd '$REPO' && env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release"` + `scripts/image mkimage`
- 结果：release rc=0（327/327，零真实 FAIL），mkimage rc=0
- 耗时：release 约 15 分钟（kodi 全量重编），mkimage 约 1 分钟

## 四、产物 SHA-256

| 文件 | SHA-256 |
|---|---|
| Dune-HD-Pro-Vision-4K_1.0.1R1beta68.tar | `ecb551379f5c3b3eddde65a3ea75daf90440badd29d4bfdba6dbe7e6ff5803ba` |
| Dune-HD-Pro-Vision-4K_1.0.1R1beta68-Generic.img.gz | `869979b26013f73b59aab534931e1c9b82f45e8f4faa31b8188efb710849d059` |
| dune-selftest.sh (v5.1) | `4cec962b22a41f0a646e301d091c4355349eb7bc6841c0c309fe7bd9e8487e13` |

kodi.bin MD5：`e39dcc5bc5f97c0fdc014ee65c04f573`

## 五、产物级验证

- ABI 门禁 PASS：`PersistSettings=0x12868f8 size=2576`、`D2=0x1289810 size=1328`（地址较上一版 `0x12866c0`/`0x12895d8` 变化，确认 kodi.bin 已重编）
- dune-control `1.0.8`、皮肤 `2.0.0~rc142`、selftest `5.1`、os-release `beta68`
- kodi.bin 含 R172 `Skipping custom window`、R173 `playback path ... (isoPath=)` / `sync complete ... (N ISO)`、R174 `probing detected format` 字符串

## 六、门禁复测（全部通过）

| 门禁 | 结果 |
|---|---|
| lint.sh -v | FAIL=0 SKIP=0 |
| smoke-test-dune | PASS=405 FAIL=0 SKIP=29 |
| verify-kdk | PASS（errors=0） |
| skin_button_contract | PASS (78 checks) |
| aarch64 ASan+UBSan | 8 组 PASS |
| compile_check_all | 21/21 通过（零 rej/orig） |
| run_tests | PASS=78 FAIL=0 |
| compile_check_dvl5 | 2/2 通过 |
| fastvfs | PASS=36 FAIL=0 |

## 七、发布

- 新产物与 selftest 5.1 已复制到 `/workspace/firmware-site/`
- `build.py` 三处 SHA 更新、selftest 说明 v5.0→v5.1、补充 R171–R174 用户视角说明
- 真机回归矩阵第 16 条补 R173/R174 验收点，第 12 条 selftest 版本/SHA 同步
- 更新日志 beta68 段补 Vivid+、Emby 窗口冲突、ISO 播放、播放日志、selftest v5.1 说明（去 AI 味，用户视角，不写编译测试内容）
- `index.html` 已重新生成，实算 SHA 与站点声明一致，旧 SHA 零残留

## 八、待用户处理

- 真机验收 16 条（重点第 16 条新增的 ISO 播放路径与播放日志核验）
- Gitee 推送凭证（历史 token 已失效，GitHub 已通过官方 IP SSH 别名同步）

## 九、日志归档

原始日志存放于 `cache/incremental-r174-20261220-212019/`（按用户要求缓存在项目 cache），关键日志同时归档到 `docs/fix/logs/R174/`。
