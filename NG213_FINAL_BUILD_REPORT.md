# NG 21.3 / avdvplus R10 全量编译最终报告

> 生成时间：2026-12-06 10:35 CST
> 源码基线：`avdvplus/CoreELEC` 分支 `coreelec-21-cpm`，HEAD `55282781`，NG 21.3 / Omega
> 编译副本：`/home/builder/build-ng213`
> 目标设备：腾讯极光 4Pro（S905X4-J / sc2），内核 4.9.269

## 一、最终结果（✅ 全量编译成功）

| 项目 | 结果 |
|---|---|
| 编译退出码 | **0**（`make release` 成功，日志 `cache/build-ng213-resume25.log`） |
| 致命错误数 | **0** |
| 构建步骤 | 328 步全部 DONE |
| 镜像产物 | `.system` 191M + `.kernel` 20M + `.tar` 212M |
| 镜像时间戳 | `DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261206101924` |
| tar.sha256 | `29cc26399cc21137b0dec9295f99aa7987aa0d1c308df400346f2e68189f01cc` |

## 二、镜像内容深度回读校验（全部通过）

| 校验项 | 结果 |
|---|---|
| 皮肤 | 仅 `skin.dunehd`，内置 Estuary/avdvplus **0 残留** |
| 默认皮肤 | 镜像内 `config/guisettings.xml` = `skin.dunehd` ✅ |
| 设置插件 | `script.dune-settings` 已进入镜像（59 个文件，含 addon.xml/default.py/vs10-engine.sh）✅ |
| 4Pro DTB | `3rdparty/bootloader/dtb.img` 87,302 bytes，model=`Tencent Aurora Box 4pro` / `amlogic, sc2` |
| device_trees | 从 92 个裁剪到 **14 个**（仅 `sc2_s905x4*`）✅ |
| 开机画面 | Dune 原厂 bootanimation（75 帧，无 CoreELEC 字样），boot-logo 8bpp BMP |
| ccache | 独立目录 `cache/ccache` 1.5G，**build 目录内 0 个** `.ccache*` ✅ |

## 三、本轮（resume21→25）修复的技术问题

编译从 322/328 一路推进到成功，解决了 5 个新障碍：

### 1. CoreELEC-settings 纹理目录缺失（resume20→22）
- **错误**：`cp: cannot stat 'textures/DuneHD/*.png'`
- **根因**：包从 GitHub 拉取，`textures/` 下只有 `CoreELEC` 目录，而 `DISTRONAME=DuneHD`
- **修复**：在 `CoreELEC-settings/package.mk` 增加 `pre_make_target()` 钩子，解包后创建 `textures/DuneHD/` 并用 Dune HD logo 替换带 CoreELEC 字样的 `logo.png`
- **附带**：生成 440×128 透明背景 Dune HD logo（`dunehd-logo.png`），消除设置界面 CoreELEC 字样

### 2. libdvdcss GitHub 502（resume22）
- **错误**：Kodi CMake 内部从 `github.com/xbmc/libdvdcss` 下载返回 502
- **根因**：package.mk 的 ghfast 镜像对 Kodi 内部 CMake 下载不生效
- **修复**：预下载 libdvdcss/libdvdnav/libdvdread 三个库到 `sources/`，SHA512 全部匹配，Kodi 通过 `-D*_URL=<本地文件>` 走本地

### 3. Kodi CMv4.0 API 缺失（resume23→24）
- **错误**：`dovi_rpu_add_cmv40_safe_default_metadata was not declared`
- **根因**：预编译 libdovi 3.3.1 无此 API（3.4.0 才有）；源码构建 3.4.0 需 rust/llvm 自举（`ci-artifacts.rust-lang.org` 404 死结）
- **修复**：新增 patch `kodi/patches/kodi-dovi-cmv40-compat.patch`，用 `RPU_PARSER_MINOR >= 4` 条件编译优雅降级：3.3.1 下跳过 CMv4.0 默认 metadata 注入这一边缘增强，**核心 VS10 / Profile 7→8.1 转换完全保留**
- **取舍说明**：完整 CMv4.0 注入需 libdovi 3.4.0 + rust 自举（耗时 1-2h、8G 内存 OOM 风险、static.rust-lang.org 不可达）。为可靠完成编译，采用降级；未来如需启用，可切 `BUILD_FROM_SRC=yes` 并解决 llvm/rust 源后重编

### 4. dune-settings 未进入镜像（深度校验发现）
- **根因**：`PKG_IS_ADDON=yes` 的包经 `ADDITIONAL_PACKAGES` 走普通 INSTALL 流程，该流程只调 `makeinstall_target()` 不调 `addon()`，而原包只定义了 `addon()`
- **修复**：给 `dune-settings/package.mk` 增加 `makeinstall_target()`，直接复制 source 到 `usr/share/kodi/addons/script.dune-settings/`，并清理缓存目录

### 5. device_trees 混入全机型 DTB（深度校验发现）
- **根因**：`linux/package.mk` 的 `makeinstall_target` 复制全部 amlogic DTB
- **修复**：改为只复制 `sc2_s905x4*.dtb`，镜像 DTB 从 92 → 14

## 四、此前已完成的定制（本轮复测确认仍在）

- ✅ 自研 `skin.dunehd` 唯一皮肤并默认（内置皮肤物理删除并备份至 `backup-skins-removed/`）
- ✅ 4Pro DTB（`dtb.img` + `sc2_s905x4_tencent_aurora4pro.dtb`），`dtb.conf` 清空 multidtb
- ✅ 驱动裁剪（保留 gpu-aml/media_modules-aml/opentee/brcmfmac/firmware，删除非 4Pro 无线驱动）
- ✅ 自研 `script.dune-settings` 设置插件（FRAMERATE_OPTS/HDR_MODE_MASK/_vs10_get_mode）
- ✅ Dune 原厂开机/升级/扩容画面替换（无 CoreELEC 字样）
- ✅ 6 个第三方库升级到位（libbluray 1.5.0 / ffmpeg / dav1d / libass / libaacs / htop）
- ✅ ccache 独立 `cache/` 目录
- ✅ CE22 源码已删除，NG21.3 快照可回滚（`backup/ng213-customized-snapshot.tar.gz`）

## 五、交付文件

- 镜像目录：`/home/builder/build-ng213/target/`（.system / .kernel / .tar / .tar.sha256）
- 校验日志：`cache/build-ng213-resume25.log`
- 校验脚本：`scripts/verify_final_build.sh`、`scripts/verify_image_content.sh`
- 回滚点：`backup/ng213-customized-snapshot.tar.gz`

## 六、备注

- 打包 `.img.gz`（可直接烧录的合并镜像）此前用户明确"打包可先不打包"，本轮未执行，如需可再生成。
- 编译镜像产物均在 `/home/builder/build-ng213/target/`，源码树改动已同步到 `/workspace/blu-ray-player-system-backup/CoreELEC-cpm`（两处 package.mk 一致）。
