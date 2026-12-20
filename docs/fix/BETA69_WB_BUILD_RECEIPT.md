# beta69 增量编译与发布回执（WB）

日期：2026-12-21
仓库分支：`coreelec-21-cpm`
对外版本：`1.0.1R1beta69`（版本单点由 beta68 升级，R171–R176 纳入本版）
执行方式：强制重装 4 个漏装插件 + 清理 kodi/dune 插件产物后增量编译，其余包复用构建缓存。

## 一、本轮纳入的变更

从 GitHub 快进合并 3 个提交（无分叉，基线 `5293185594`）：

| 提交 | 内容 |
|---|---|
| `75500e52af` | R175 Emby 同步时替换旧 ISO 路径、清理重复/残留影片行，补日志与门禁 |
| `985674610b` | R175 文档补 WB 漏装插件清理与重编步骤 |
| `5293185594`（已合并） | R176 FastVFS LRU/ISO/MKV 链路审计、Range 校验与 INFO 日志补齐 |

加上一轮已合并的 R171（Vivid+）、R172（Emby 窗口冲突）、R173（ISO 路径）、R174（播放日志），beta69 共纳入 R171–R176。

## 二、关键修复点：beta68 漏装的 4 个内置插件

R175 真机日志审计发现 beta68 镜像缺 4 个内置插件，导致界面回退英文、过滤影片/TinyPPI 不可用：

- `resource.language.zh_cn`（中文语言包）
- `plugin.video.filteredmovies`（过滤影片）
- `script.module.sidedata`
- `script.tinyppi`（播放信息）

本轮构建前删除这 4 个包的 stamp 与 build 目录强制重装，构建后核对镜像 `/usr/share/kodi/addons/` 下 4 个 addon 全部存在。这是 beta69 相对 beta68 的重要产物差异。

## 三、补丁验证

R175/R176 改了 `kodi-101.50-builtin-fastvfs.patch` 与 `kodi-102-native-emby.patch`。干净源码按 FastVFS → Emby 顺序 `patch -p1 --fuzz=0` 验证：零 FAILED、零 offset、零 fuzz、零 rej/orig；R175 旧路径迁移日志、R176 Range 校验/INFO 日志功能字符串全部到位。（上一轮修正的 R172/R174 hunk 行号保留完好。）

## 四、构建

- 命令：`runuser -u builder -- sh -c "cd '$REPO' && env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release"` + `scripts/image mkimage`
- 结果：release rc=0（327/327，零真实 FAIL），mkimage rc=0
- 耗时：release 约 13 分钟，mkimage 约 1 分钟

## 五、产物 SHA-256

| 文件 | SHA-256 |
|---|---|
| Dune-HD-Pro-Vision-4K_1.0.1R1beta69.tar | `68ef0bb8e3d56c25f8f214934a0981b7dcfde41bc0f999b066f19b4879d48502` |
| Dune-HD-Pro-Vision-4K_1.0.1R1beta69-Generic.img.gz | `c8fcca415d309e98dfa48859afa97155687bc9735129cf57a8274a4c9a7c34a9` |

kodi.bin MD5：`3f0b41369819a9f36d9634db8f022c78`

## 六、产物级验证

- ABI 门禁 PASS：`PersistSettings=0x1286c28 size=2576`、`D2=0x1289b40 size=1328`（地址较 beta68 变化，确认 kodi.bin 重编）
- 4 个内置插件全部进镜像（resource.language.zh_cn / filteredmovies / tinyppi / sidedata）
- 皮肤 `2.0.0~rc142`、selftest `5.1`、os-release `beta69`
- kodi.bin 含 R175 `legacy path migration`/`replacing legacy movie path`、R176 `FastVFS: opened size=`/`tail prefetch ok`/`close summary`/`playing Emby item` 字符串

## 七、门禁复测（全部通过）

| 门禁 | 结果 |
|---|---|
| lint.sh -v | FAIL=0 SKIP=0 |
| smoke-test-dune | PASS=406 FAIL=0 SKIP=29 |
| verify-kdk | PASS（errors=0） |
| skin_button_contract | PASS (78 checks) |
| aarch64 ASan+UBSan | 8 组 PASS |
| compile_check_all | 21/21 通过 |
| run_tests | PASS=78 FAIL=0 |
| compile_check_dvl5 | 2/2 通过 |
| fastvfs | PASS=36 FAIL=0 |

## 八、发布

- 新产物已复制到 `/workspace/firmware-site/`
- `build.py`：下载区两处 beta68→beta69 + SHA、title/版本徽章/日期 12-21、对外版本口径、日志路径表版本标注全部更新
- 更新日志：新增 beta69 段（R171–R176 用户视角说明，去 AI 味、不写编译测试内容），beta68 段改为历史归档，头部版本口径/对应关系同步
- 真机回归矩阵：新增第 17 条（R175/R176 验收点），判定规则 16 条→17 条
- `index.html` 已重新生成，实算 SHA 与站点声明一致，旧 beta68 下载链接与 SHA 零残留

## 九、待用户处理

- 真机验收 17 条（重点第 17 条：Emby 旧路径迁移日志、FastVFS 正常级别日志、4 插件 installed、Vivid+ 开关）
- Gitee 推送凭证（历史 token 已失效，GitHub 已通过官方 IP SSH 别名同步）

## 十、日志归档

原始日志存放于 `cache/incremental-beta69-20261221-064436/`（按用户要求缓存在项目 cache），关键日志同时归档到 `docs/fix/logs/beta69/`。
