> 注（R210 更新）：`skin.bluray` 已完成清理并升至 `2.0.0~rc166`，beta73 最终构建以皮肤 rc166 + 本文 R209 的 Kodi 补丁 108 为准；请同时遵循 `docs/fix/R210_skin_cleanup.md` 与 `docs/wb-followup-R210.md`，本文件保留 R209 原始记录。

# R209 音量 OSD 0–100 线性百分比修复报告

日期：2026-12-22  
源码提交：`596f8acb5b`（R209 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta73`、皮肤 `2.0.0~rc165`、Kodi 补丁 `101.50 → 108`、`script.dune-control 1.0.14`（不变）、FilteredMovies `1.6.7` + `0007`（不变）  
关联：`docs/fix/BETA72_WB_BUILD_RECEIPT.md` §八 8.1、`docs/fix/R208_p2_ops_theme_duneremote.md`、`docs/wb-followup-R208.md`、`docs/wb-followup-R209.md`

## 一、结论

beta72 回执 §8.1 的「音量 OSD 显示 dB 负值」已按首选方案完成：Kodi 补丁 108 新增 `Player.VolumePercent` infolabel，皮肤 `DialogVolumeBar.xml` 改用它并显示百分号。满音量/静音与 0–100 线性整数口径已落实，旧 `Player.Volume`（dB）语义保留，不影响其他皮肤/插件。

| 项 | 结果 |
|---|---|
| Kodi 补丁 108 | 新增 `PLAYER_VOLUME_PERCENT=87`、`volumepercent` 映射；`GetLabel`/`GetInt` 返回 `0–100` 整数（静音 0，取整并 clamp） |
| 皮肤 rc165 | `DialogVolumeBar.xml` 标签改为 `$INFO[Player.VolumePercent]%`；版本、news、changelog、package.mk 同步 |
| 门禁 | `compile_check_all.sh` 纳入 108（六补丁）；`smoke-test-dune` 新增 R209 段并更新所有 rc165/beta73 断言；`verify-kdk` 精确放行补丁新增标签 |
| 发布 | `options` 升 `1.0.1R1beta73`，新增 `release-notes-1.0.1R1beta73` |

## 二、改动明细

### 1. Kodi `kodi-108-r209-volume-percent.patch`

文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-108-r209-volume-percent.patch`（仅 3 个文件，+17 行）

- `xbmc/guilib/guiinfo/GUIInfoLabels.h`：在 `PLAYER_IS_EXTERNAL 86` 后新增 `PLAYER_VOLUME_PERCENT 87`（87 未被占用）。
- `xbmc/GUIInfoManager.cpp`：`player_labels` 表在 `{"volume", PLAYER_VOLUME}` 后新增 `{"volumepercent", PLAYER_VOLUME_PERCENT}`。
- `xbmc/guilib/guiinfo/PlayerGUIInfo.cpp`：
  - 新增 `#include <algorithm>`（用于 `std::clamp`）。
  - `GetLabel` 的 `PLAYER_VOLUME` 后新增 `PLAYER_VOLUME_PERCENT` 分支：`IsMuted() ? 0 : lroundf(GetVolumePercent())`，`std::clamp(percent, 0, 100)`，`std::to_string` 返回整数文本。
  - `GetInt` 同步新增分支，返回同一 0–100 线性整数并 clamp。
- `PLAYER_VOLUME`（dB）分支未改动，避免破坏现有皮肤/插件语义。

### 2. 皮肤 `skin.bluray 2.0.0~rc165`

- `files/1080p/DialogVolumeBar.xml`：`$INFO[Player.Volume]` → `$INFO[Player.VolumePercent]%`；静音显示 `0%`，满音量显示 `100%`，无 dB/负号。
- `files/addon.xml`：版本 rc165，news 增加 R209 条目；`package.mk` 的 `PKG_VERSION` 同步 rc165；`files/changelog.txt` 新增 rc165 条目。
- `verify/infolabels.txt`：在 `[player]` 增加 `volumepercent` 并注明来自补丁 108。
- `scripts/verify-kdk`：kdk 3.4.0 的 Kodi Omega 快照不认识项目自定义标签，包装脚本仅精确过滤 `xml.unknown-infolabel` 且 subject 为 `Player.VolumePercent` 的报错；其他未知标签仍阻断。未使用 `kdk-ignore`（保持 0）。

### 3. 版本、门禁与发布说明

- `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG="1.0.1R1beta73"`。
- 新增 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta73`：说明 R209、需同时重编 Kodi 108 + 皮肤 rc165，保留 beta72 全部修复。
- `tools/emby-r146/compile_check_all.sh`：`P_VOLUME` 纳入 101.50/102/105/106/107/108 六补丁序列与 `--patch` 列表。
- `scripts/smoke-test-dune`：
  - 全部皮肤版本断言由 rc164 升 rc165（含 selftest 负向用例的 sed 输入）。
  - 新增 30s R209 段：校验补丁关键符号/夹紧逻辑、皮肤 rc165 与 `DialogVolumeBar.xml` 标签、infolabels 白名单、`verify-kdk` 放行登记、beta73 options/release-notes。
  - 更新 `compile_check_all.sh` 六补丁传参断言。
- `docs/fix/R209_volume_osd_percent.md`、`docs/wb-followup-R209.md`。

## 三、P0–P3 审计与修复记录

| 级别 | 问题 | 处理 |
|---|---|---|
| P1 | 初版补丁基于上游 21.3-Omega 生成，合并到实际 `avdvplus 21.3-cpm` 基线（`kodi-e0614...`，先应用 101–107）时 `PlayerGUIInfo.cpp` 头部上下文不匹配（fork 有额外 include），`patch --fuzz=0` 失败 | 已在实际基线（`kodi-dune.tar.gz` 解包 + 101–107 后）重新生成补丁，三个文件 hunk 行号与上下文对齐；重新按序应用 101→108 + dovi 零 fuzz 通过、`.rej/.orig=0`，并与目标文件逐字节比对一致 |
| P2 | 皮肤审计与 kdk 不认识项目新增 infolabel，若直接改皮肤会失败 | `infolabels.txt` 登记 `volumepercent`（注释来源）；`verify-kdk` 仅放行补丁 108 的 `Player.VolumePercent`，保留其他 unknown-infolabel error；`verify-skin-clean` 仍要求 kdk-ignore=0 |
| P2 | 门禁未覆盖新补丁/新版本 | `compile_check_all.sh` 纳入 108；smoke 新增 R209 段并同步 rc165/beta73；发布说明同步 |
| P3 | 语义与边界核对 | 保留旧 `Player.Volume` dB；新标签静音为 0、非静音线性取整后 clamp 0–100；不改数据库/网络/权限逻辑 |

## 四、本机验证结果（提交前实际执行）

| 门禁 | 结果 |
|---|---|
| 干净基线补丁序列 | PASS：`kodi-dune.tar.gz` 解包后按 `101.50→102→103→104→105→106→107→108→dovi-cmv40-compat` 全部 `patch -p1 --fuzz=0 --batch` 成功，`.rej/.orig=0`；三个受检文件与基线后目标文件逐字节一致 |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过：xml 81 / info 129 / var 92 / include 568 / texture 485 / po 282 / localize 352(94) / version 1 / focus 203 |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| `python3 scripts/verify-skin-clean.py` | PASS：include 58 / media 117 / 透明误用 0 / kdk-ignore 0 / 版本一致 |
| `python3 scripts/skin_button_contract.py` | PASS：78 checks |
| `bash scripts/lint.sh -v` | PASS：FAIL=0 SKIP=1（aarch64 交叉 ASan 工具未安装，SKIP）；Python/Shell/C（cppcheck/clang-tidy/本机 ASan）/kdk 全过 |
| `bash scripts/smoke-test-dune` | PASS=317 FAIL=0 SKIP=113（113 条镜像级判据因本机无构建产物/工具链 SKIP） |
| `bash tools/emby-r146/compile_check_all.sh` | 本机 SKIP（退出码 3）：无 `sources/kodi/kodi-e0614*.tar.gz` 与含 `compile_commands.json` 的构建目录；实际交叉编译需 WB 在完整构建树执行（应覆盖 46 个受检 C/C++ 文件：原 44 + 108 的 `GUIInfoManager.cpp`、`PlayerGUIInfo.cpp`） |

## 五、文件清单

- 新增：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-108-r209-volume-percent.patch`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta73`
- 修改：`packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVolumeBar.xml`、`files/addon.xml`、`files/changelog.txt`、`package.mk`、`verify/infolabels.txt`
- 修改：`projects/Amlogic-ce/devices/Amlogic-ng/options`、`tools/emby-r146/compile_check_all.sh`、`scripts/smoke-test-dune`、`scripts/verify-kdk`
- 文档：`docs/fix/R209_volume_osd_percent.md`、`docs/wb-followup-R209.md`

## 六、仍需 WB / 真机闭环

1. WB clean 重编 Kodi（101.50→108，含 dovi 兼容补丁按构建链）+ `skin.bluray rc165`，打包 `beta73`；确认 `kodi.bin` 含 `volumepercent` 且 `compile_check_all.sh` 六补丁/46 文件通过。
2. 真机按音量键验收：静音 `0%`、中间值线性整数（无负号/无 dB）、满音量 `100%`；同时回归 beta72 真机矩阵（ISO 播放、OSD 导航、有声不卡顿、R198–R208）。
3. 本轮未改 `dune-control`、FilteredMovies、DuneRemote，沿用 beta72 产物；§八 8.2 其余后期项仍待排期。
