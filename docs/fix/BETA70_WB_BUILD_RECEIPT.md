# beta70 增量编译与发布回执（WB）

日期：2026-12-21
仓库分支：`coreelec-21-cpm`
对外版本：`1.0.1R1beta70`（版本单点由 beta69 升级，R177–R182 纳入本版）
执行方式：清 kodi-theme-bluray / dune-control / dune-features 三包 stamp+build 强制重装；kodi C 源码未改，kodi.bin 复用缓存。

## 一、本轮纳入的变更

从 GitHub 官方 IP SSH 别名快进合并 7 个提交（无分叉，基线 `100725920d` → `7576b0378b`）：

| 提交 | 内容 |
|---|---|
| `2c6b66c6de` | R177 播放 OSD「更多」浮层重做圆角卡片图标菜单 |
| `7d18d6f1e8` | R178 海报墙排序下拉重做圆角卡片图标菜单 |
| `6173179ddb` | R179 海报墙排序下拉按 OPPO 官方玻璃列表样式重做 (rc145) |
| `4c1f849936` | R179 文档：双主题一致性核验 |
| `cad19ede5f` | R180 皮肤复测修复与 OSD 更多/画质玻璃列表重做 (rc146) |
| `3f7f6445e1` | R181 skin：公用类收口、清理死文件/死代码，kdk 0/0/0 |
| `7576b0378b` | R182 界面评审修复（OSD 安全距/逐级返回/蓝主题压暗）并两轮复测 |

皮肤 `2.0.0~rc142` → `2.0.0~rc148`，dune-control `1.0.8` → `1.0.9`，dune-selftest 仍 v5.1（脚本随 R181 皮肤公用类适配更新，SHA 变）。

## 二、aarch64 ASan 全家桶（用户要求连续两轮复测）

工具链：`gcc-aarch64-linux-gnu` 13.3.0、`qemu-aarch64` 8.2.2、sysroot `/usr/aarch64-linux-gnu`。

| 项目 | 第 1 轮 | 第 2 轮 |
|---|---|---|
| `scripts/asan-aarch64.sh`（8 组参数） | PASS | PASS |
| `scripts/lint.sh -v` host ASan+UBSan（8 组） | ok | ok |
| `scripts/lint.sh -v` aarch64 cross+qemu（8 组） | ok | ok |
| `scripts/lint.sh -v` 汇总 | FAIL=0 SKIP=0 | FAIL=0 SKIP=0 |

两轮全部零 sanitizer 报错、零死循环。日志：`asan-aarch64-r1/r2.log`、`lint-r1/r2.log`。

## 三、构建

- 命令：`runuser -u builder -- sh -c "cd '$REPO' && env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release"` + `scripts/image mkimage`
- 结果：release rc=0（327/327 DONE，零真实 FAIL），mkimage rc=0
- 耗时：release 约 1 分钟（增量），mkimage 约 1 分钟
- kodi.bin 时间戳 06:56 未变，确认复用；镜像内皮肤/dune 三包已重装为 rc148/1.0.9

## 四、产物 SHA-256

| 文件 | SHA-256 |
|---|---|
| Dune-HD-Pro-Vision-4K_1.0.1R1beta70.tar | `1b2e859da86f533becad0c5ef88e8f0d93258fade1e235b53d6b536208dc0e9f` |
| Dune-HD-Pro-Vision-4K_1.0.1R1beta70-Generic.img.gz | `0ce347568f66b66534a10281cc20c880fb6313a932af7c6d3346bf74f89dbb10` |
| dune-selftest.txt（v5.1，R181 适配） | `73c5424544d38b47869dc78994ca2db406a8729d044c32dc05ca3b09a3345cdc` |

kodi.bin ABI 门禁 PASS：`PersistSettings=0x1286c28 size=2576`、`D2=0x1289b40 size=1328`（与 beta69 一致，确认重编未发生、复用成功）。

## 五、产物级验证

- os-release：VERSION / PRETTY_NAME 均为 `1.0.1R1beta70`
- /etc/release-notes 首行为 beta70（皮肤 rc148、dune-control 1.0.9、selftest v5.1）
- 镜像内皮肤 version=`2.0.0~rc148`、dune-control version=`1.0.9`
- 新增皮肤资源已进镜像：`osd_menu_border_416/462/508/554.png`、`sort_panel_border.png`、`sort_dot.png`
- R181 皮肤公用类 `HomeNavButton` 在 Includes.xml/Home.xml 收口到位
- 4 个内置插件全部进镜像（zh_cn / filteredmovies / tinyppi / sidedata）
- 镜像内 selftest 与源码一致（R181 适配）

## 六、门禁复测（全部通过）

| 门禁 | 结果 |
|---|---|
| aarch64 ASan 全家桶（两轮） | 两轮均 PASS |
| lint.sh -v | FAIL=0 SKIP=0 |
| smoke-test-dune | PASS=410 FAIL=0 SKIP=29 |
| verify-kdk | PASS（errors=0 warnings=0 muted=0） |
| skin_button_contract | PASS (78 checks) |
| verify-skin-clean | PASS（include 53 / media 100 全引用 / 0 死项） |
| compile_check_all | 21/21 通过 |
| run_tests | PASS=78 FAIL=0 |
| compile_check_dvl5 | 2/2 通过 |
| fastvfs | PASS=36 FAIL=0 |

smoke 较 beta69（406）新增 4 条，为 R177–R182 界面断言（OSD 安全距/逐级返回/画质卡片/版本 rc148+1.0.9）。

## 七、发布

- 新产物已复制到 `/workspace/firmware-site/`
- `build.py`：下载区两处 beta69→beta70 + SHA、标题/版本徽章/日期 12-21、对外版本口径、日志路径版本标注、selftest SHA 全部更新
- 更新日志：新增 beta70 段（R177–R182 用户视角说明，去 AI 味、不写编译测试内容），beta69 段改历史归档，头部版本口径/对应关系同步
- 真机回归矩阵：新增第 18 条（R177–R182 界面验收），16/17 条→18 条，selftest SHA 更新
- `index.html` / `log-paths.html` 已重新生成；beta70 下载链接 4 处、beta69 旧下载链接 0、旧 selftest SHA 0、版本徽章/日志段到位

## 八、待用户处理

- 真机验收 18 条（重点第 18 条：OSD 更多浮层不压进度条、画质玻璃卡片、排序下拉、逐级返回、蓝主题压暗观感）
- Gitee 推送凭证（历史 token 已失效；本轮未推送远端，GitHub 通过官方 IP SSH 别名拉取）

## 九、日志归档

原始日志缓存在 `cache/incremental-beta70-asan-20261221-095022/`（按用户要求缓存在项目 cache），关键日志同时归档到 `docs/fix/logs/beta70/`。
