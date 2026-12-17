# R138 上游 LibreELEC 同步与 CoreELEC 21.3 核对

## 官方 CoreELEC 的同步方式

检查 `CoreELEC/CoreELEC` 的 `coreelec-21` 分支后确认，官方做法就是：

```bash
git remote add LibreELEC.tv https://github.com/LibreELEC/LibreELEC.tv.git
git fetch LibreELEC.tv libreelec-12.0
git merge LibreELEC.tv/libreelec-12.0
```

- 官方 `coreelec-21` 周期性地以 merge commit 合并
  `LibreELEC.tv/libreelec-12.0`（例如 2026-09-13 的 `15970b8e46`）。
- 合并时 CoreELEC 自己的发行版/项目定制留在第一父链；冲突时保留 CoreELEC
  自有包/设备改动，吸收 LibreELEC 的包版本与公共修复。
- 与普通上游升级不同，LibreELEC 12.0 分支目前**仍是 Kodi 21.2-Omega**；
  CoreELEC 的 Amlogic 镜像另走自己的 `CoreELEC/xbmc` 分支 `aml-4.9-21.3`
  （`version.txt` 为 21.3.0）。

## 本项目同步基线与实际处理

- 本地分支历史与官方 `coreelec-21` 在 2016 年之后被重构过（同一树快照对应
  不同 commit hash），直接 `git merge LibreELEC.tv/libreelec-12.0` 会产生大量
  与内容无关的历史冲突。
- 但本地 `835cd53394` 的树与官方 `f01160d401` 完全一致，两者对应的上游
  LibreELEC 合并快照都是 `d20c271763`（LibreELEC PR #10701，2025-11-14）。
- 因此按官方合并的**内容等价方式**处理：计算
  `d20c271763..LibreELEC.tv/libreelec-12.0`（当前 tip `7cf13a1fbd`，82 个提交）
  的净变更，只合入被改动的 10 个文件，并保留本地构建镜像前缀
  `https://ghfast.top/`、自定义版本和 Amlogic/Dune 定制。

### 已同步（保留 ghfast 镜像）

| 文件 | 本地旧值 | 上游新值 |
|---|---|---|
| `inputstream.adaptive/package.mk` | 21.5.22-Omega | **21.5.25-Omega**，删除 aarch64 `libcdm_aarch64_loader.so` 打包块 |
| `pvr.mythtv/package.mk` | 21.3.6-Omega | **21.3.20-Omega** |
| `hyperhdr/package.mk` | 21.0.0.0 / REV 1 | **22.0.0.0 / REV 2**，`touch external/flatbuffers/.git`，二进制安装路径 `/usr/bin/hyperhdr` |
| `hyperhdr-lunasvg/package.mk` | `610b8bf5...` | **`83c58df8...`** |
| `tools/mkpkg/update_binary-addons` | 旧版 | 上游新版：新增 `-c/--commit` 自动提交与 `PKG_VERSION` 变更日志 |

### 核对后无需改动（本地已对齐上游 tip）

- `peripheral.joystick` 21.1.23-Omega
- `pvr.sledovanitv.cz` 21.6.1-Omega
- `pvr.teleboy` 21.0.5-Omega（已含 `sqlite` 依赖）
- `pvr.waipu` 21.12.6-Omega
- `pvr.zattoo` 21.0.7-Omega
- `librespot` 0.8.0（已在旧同步中更新，仅保留 ghfast 镜像和本机构建参数）

### 未纳入本次同步

- `firecube_lightbar` / `firecube.toolbox`：Fire TV Cube 专用，与 Dune HD Pro Vision 4K 无关。
- `aml-vnc` 1.4.0：CoreELEC 自有可选 VNC 插件（不是 LibreELEC 上游改动），当前未进入本项目镜像包闭包；需要时再单独同步。
- 设备树/内核/Blu-ray/Amlogic 包未受本次上游 10 个文件影响。

## 21.3 版本是否需要同步

- **LibreELEC 上游没有 21.3 同步项**：`libreelec-12.0` 的通用 Kodi 包仍是 `21.2-Omega`，最近 82 个提交里只更新了上述二方插件与工具。
- **官方 CoreELEC 的 Amlogic 21.3 分支**：`projects/Amlogic-ce/packages/mediacenter/kodi/package.mk` 使用
  `CoreELEC/xbmc` 分支 `aml-4.9-21.3` @ `acc0fc66bc6af69c31a93c5d17e36900343263b7`，
  该分支最新增加的 3 个提交（2025-11-04）为：
  - `bd32cb21c9` `BitstreamConverter: Refactor Dolby Vision RPU processing`
  - `4366398177` `BitstreamConverter: Add option to set level 5 metadata to zero offsets`
  - `acc0fc66bc` `[Amlogic] Add Dolby Vision setting to set zero L5 metadata`
- 本项目 Amlogic 项目包继续使用 `avdvplus/xbmc` 分支 `aml-4.9-21.3-cpm` @
  `e0614d7a6713369bbcfe42152223f1cdaec3dbf1`：已包含 Kodi 21.3.0 正式版
  （commit `7d8a18f641`）及其后 16 个 DV/CPM/播放修复提交，**Kodi 21.3 本体不需要再升级**。
- 唯一缺项是官方 `acc0fc66bc` 引入的“Dolby Vision L5 active area 元数据清零覆盖”设置。
  avdvplus 分支的 `BitstreamConverter` 已改为另一套 DV/CMv4.0 实现，不能直接 cherry-pick
  官方这 3 个提交；如需该功能应按 avdvplus 架构单独移植并实现对应 GUI 设置，
  本次不作为上游同步强行覆盖，避免破坏 CPM 定制。

## 验证

- 改动 `package.mk` 与 `update_binary-addons` 语法检查通过（`bash -n`）。
- 与 LibreELEC `libreelec-12.0` tip 对比：已同步的 5 个文件中仅剩 `ghfast.top` 镜像 URL 差异，无版本/SHA 漂移。
- 全量冒烟 `bash scripts/smoke-test-dune`：通过，无回归。
- 当前环境无完整 CoreELEC 构建树，未重新编译含 `inputstream.adaptive 21.5.25` / `pvr.mythtv 21.3.20` / `hyperhdr 22.0.0.0` 的固件包，需构建机回归。