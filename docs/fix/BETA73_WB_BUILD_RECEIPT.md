# beta73 构建回执（WB · R209–R210）

日期：2026-12-22
版本：`1.0.1R1beta73`
源码基线：`9365dcb0f0`（R210 docs；R210 源码 `7fd6ba286a`，R209 源码 `596f8acb5b`；上一笔 WB beta72 docs `749b7259df`）
皮肤：`2.0.0~rc166` · dune-control：`1.0.14`（不变） · FilteredMovies：`1.6.7` + 补丁 `0007`（不变） · Kodi 补丁：`101.50→102→103→104→105→106→107→108→dovi-cmv40-compat`（新增 108 音量百分比） · dune-selftest：`v5.2`（SHA 不变）
cache：`cache/cleanbuild-beta73-20261222/`（清理清单 `cleanup-manifest.txt`，全套门禁日志在该目录）

## 一、拉取与代码升级

- GitHub 官方 IP SSH 快进合并 4 个提交（`749b7259df`→`9365dcb0f0`，无分叉）：
  - `596f8acb5b` R209：Kodi 补丁 108（`Player.VolumePercent` infolabel，音量 OSD 0–100）+ 皮肤 rc165。
  - `7fd6ba286a` R210：皮肤清理 rc166（双语 strings.po 各删 22 条死字符串 282→260）+ 死字符串门禁；皮肤由 rc165 升 rc166。
  - 两个 docs 提交（R209/R210 修复报告与 WB 交接单）。
- 代码升级落点：回应用户上一轮登记的音量 dB 显示问题——Kodi 21 原生 `Player.Volume` 固定返回 `%2.1f` dB 且无百分比变体；补丁 108 新增 `volumepercent` infolabel（0–100 线性、静音 0、clamp 0–100，保留旧 dB 语义），皮肤 `DialogVolumeBar.xml` 改用 `$INFO[Player.VolumePercent]%`。
- 修正：`release-notes-1.0.1R1beta73` 正文第 9 行残留 R209 的「皮肤 rc165」口径，改为 rc166 后再编译入镜像（首行本已为 rc166）。

## 二、构建目录清理（用户明确授权）

- 清理前证据留档 `cache/cleanbuild-beta73-20261222/cleanup-manifest.txt`。
- 物理删除整个构建目录 `build.DuneHD-Amlogic-ng.arm-21`（27G），从零 clean build。
- 物理删除老源码包 `sources/kodi/kodi-21.3-Omega.tar.gz` 及配套 `.sha256`/`.url`（上游原版，项目 `package.mk` 实际用 fork 基线 `e0614...`，compile_check 亦只认 e0614）。
- 保留：`/root/.cache/ccache`（132M）、`sources/` 全部包（含在用的 `kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1.tar.gz`，SHA256 `a4dc38e5...d3b5`）。

## 三、编译

| 步骤 | 结果 |
|---|---|
| release clean build | rc=0，1h35m，BUILD SUCCESSFUL；327 包全编；补丁按序应用 101.50→108→dovi-cmv40-compat，零 fuzz |
| kodi.bin | 从零新编，含 `volumepercent` 字符串；ABI 门禁 `PersistSettings=0x1288d40`（beta72 为 `0x1288cc0`，增量符合补丁 108 代码增量） |
| mkimage | rc=0，2m8s，生成 beta73 tar/img.gz/system/kernel |

## 四、安装树/镜像校验

- skin rc166，无 rc165 残留；`DialogVolumeBar.xml` = `$INFO[Player.VolumePercent]%`。
- 双语 `strings.po` 各 260 条（R210 清理到位，死字符串 ID 已移除）。
- `release-notes` 首行 `1.0.1R1beta73（皮肤 2.0.0~rc166，dune-control 1.0.14，dune-selftest v5.2）`，与版本单点 `DUNE_RELEASE_TAG` 一致。
- 镜像内 selftest v5.2，SHA 保持 `fa2d0ae5...893d`。
- dune-control 1.0.14、FilteredMovies 0007 沿用 beta72 产物，未回退。

## 五、构建后门禁（全绿）

| 门禁 | 结果 |
|---|---|
| compile_check_all | 0 FAIL（六补丁、46 受检 C/C++ 文件，含 108 的 GUIInfoManager.cpp / PlayerGUIInfo.cpp） |
| verify-kdk --strict | errors=0 warnings=0 muted=0 PASS |
| skin_audit.py | 全部通过（focus 203 项失败 0） |
| verify-skin-clean.py | PASS（字符串无死项、版本一致、include 58 / media 117、kdk-ignore 0） |
| skin_button_contract.py | PASS 78 checks |
| smoke-test-dune | PASS=434 FAIL=0 SKIP=29 |
| lint.sh -v ×2 | FAIL=0 SKIP=0（Python/Shell/C 全过 + aarch64 ASan 8 组） |
| asan-aarch64.sh ×2 | PASS 8 组参数 |
| verify-kodi-bin.py（ABI） | PASS |

门禁异常闭环：首次 lint/smoke 各出现 1 项 FAIL，均非代码问题——
1) smoke「固件包缺失」：mkimage 前跑，镜像尚未生成；mkimage 后重跑即 PASS=434 FAIL=0。
2) lint aarch64 ASan rc=255：`qemu-aarch64: Could not open '/lib/ld-linux-aarch64.so.1'`；根因是本次调用误传不存在的 `AARCH64_SYSROOT=/home/user/.local/crossroot/...`，而 `asan-aarch64.sh` 默认 `SYSROOT=/usr/aarch64-linux-gnu`（loader 实际在此）。按系统默认重跑两轮全过，非门禁/代码缺陷。

## 六、产物与发布

| 项 | 值 |
|---|---|
| tar | `112bc6a9fbfafb82c97afa07ea1f56368f5978fe03b1d8dd2421b8d5f3918935` |
| img.gz | `b18f554e147340a8665425488122ab4484547cafb59dc9f65c677f70d65d5ca7` |
| dune-selftest.txt (v5.2) | `fa2d0ae5e661462fece8061cf2537539395238fea93724d0be790432b954893d`（不变） |

站点 `/workspace/firmware-site/`：下载区双包 + SHA、标题/版本徽章/日期、日志路径版本标注、README 版本口径全部更新为 beta73；beta73 镜像包已复制到下载区，SHA 三方一致（构建产物 / 站点 .sha256 / 页面）。站点内嵌更新日志动态读取 `/workspace/DuneHD-ProVision4K-更新日志.md`，已新增 beta73 段（用户视角：音量条 0–100、皮肤清理；去 AI 味、不写编译测试内容），beta72 归档；真机回归矩阵扩到 21 条，新增第 21 条 R209–R210 验收。index.html / log-paths.html 已重生成：beta73 下载链接 4 处、beta72 旧链接 0、旧 SHA 0、新 SHA 各 1、selftest SHA 2 处。

## 七、DuneRemote（按红线不处理）

DuneRemote 1.3.8 APK 的构建/签名/分发属 APK 范畴，用户红线「只搞固件、不搞 APK」，本轮不构建、不搬运、不分发。

## 八、待用户真机验收

真机 21 条，重点第 21 条：版本 beta73/皮肤 rc166；音量 OSD 静音 0%、约一半线性整数、满音量 100%，无负号/无 dB/无空标签，快速连按与多场景一致，`kodi.log` 无 `Player.VolumePercent` 未知标签报错；皮肤清理后主界面/设置/详情页/OSD/FilteredMovies 插件无空文案空标签、四主题正常；回归 beta72 第 20 条 20 项与 R198–R208。日志脱敏后回传（去 token / 密码 / api_key / 签名 URL / emby_session.json）。

> 本回执为构建事实记录，重要决策请经专业人员核验；固件为 beta 版，稳定后再发布 1.0.1R1。
