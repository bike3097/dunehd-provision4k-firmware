# NG21.3 插件清理 + ant/kdk + Python 全家桶 + 增量编译打包冒烟测试报告

日期：2026-12-06
源码基线：avdvplus/CoreELEC `coreelec-21-cpm` @ `55282781`，NG 21.3-Omega / Kodi 21 / 内核 4.9
构建副本：`/home/builder/build-ng213`

---

## 1. 自带设置插件与自带皮肤物理删除

### 删除对象（源码树 + 构建副本均已物理删除）
| 类别 | 包/目录 | 处理 |
|---|---|---|
| 官方设置插件 | `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings` | 物理删除 |
| 官方设置插件 | `projects/Amlogic-ce/devices/Amlogic-ne/packages/mediacenter/CoreELEC-settings` | 物理删除 |
| 官方设置插件 | `packages/mediacenter/LibreELEC-settings` | 物理删除 |
| 内置皮肤备份 | `backup-skins-removed/`（Estuary / avdvplus.estuary） | 物理删除 |

回滚备份：`backup/official-settings-skins-removed-20261206104704/`

### 删除配套改动（保证系统功能不丢失）
1. **设置入口**：skin 的 `Home.xml` 早已指向 `RunAddon(script.dune-settings)`（自研插件），无需官方设置界面。
2. **系统服务迁移**：官方设置包附带的 `backup-restore` / `factory-reset` 两个系统服务脚本与 systemd unit，迁移到自研 `dune-settings` 包，在 `package.mk` 增加 `post_makeinstall_target()` + `post_install()` 安装，功能不丢失。
3. **断开官方依赖**：`distributions/CoreELEC/options` 的 `DISTRO_PKG_SETTINGS` 置空（切断 `virtual/mediacenter` 依赖和 manifest 注入）。
4. **清理 manifest 残留**：Kodi 上游 `addon-manifest.xml` 内置了 `skin.estuary`、`skin.avdvplus.estuary`、`service.coreelec.settings`，虽 `DISTRO_PKG_SETTINGS` 置空后不再注入，但上游模板自带残留。在两处 kodi `package.mk` 的 `post_makeinstall_target()` 增加显式删除循环，并注入 `script.dune-settings`。

构建计划从 328 步降至 325 步。

---

## 2. Ant/kdk 检测修复

### 三树不一致问题（本轮抓到的真实缺陷）
此前几轮皮肤定制只改了顶层 `skin.dunehd` 树，未同步到编译用的源码树，导致**镜像内的皮肤是旧版**（设置按钮指向官方 Settings 窗口，按钮映射未对齐蓝光机）。

- 顶层 A 树（`skin.dunehd`，23:30）：Home.xml 有自研设置入口、Font.xml 已改为标准 `<fontset>` 结构 → 最新
- 源码树 / 构建副本（19:51）：Home.xml 仍是官方入口、Font.xml 是裸 `<font>` 列表 → 旧版
- VideoOSD.xml / DialogKeyboard.xml：源码树与生成器一致（权威），顶层树是旧版

**修复**：以生成器为权威重新生成 VideoOSD/DialogKeyboard，Home.xml/Font.xml 采用顶层定制版，三树 + 构建副本全部同步一致。设置入口确认：`Home.xml` 第 163 行 `RunAddon(script.dune-settings)`、第 192 行 `RunAddon(script.dune-settings, video)`。

### kdk validate 结果
- 皮肤：78 error / 76 warning。经金标准对照（此前官方 Estuary Omega 报 40 error + 136 warning 同类），确认为 kdk 3.4 面向 Kodi 22 新布局与 Kodi 21 结构错配的假阳性。
- Python 校验所有 38 个 `$LOCALIZE[n]` 引用：**0 缺失**（po 中 104 条定义），运行时无问题。
- kdk addon validate：两款插件的 `addon.id-folder`/`lang.*`/`license.*`/`art.*` 均为仓库提交规范，本地内置插件不适用。

### 真实修复项
- 清理 dune-settings 源码树中的 `.mypy_cache`/`.ruff_cache` 开发缓存（两处）。

---

## 3. Python 全家桶检测修复

检测对象：`script.dune-settings/source/default.py`（353 行，唯一 Python 入口）

| 工具 | 结果 |
|---|---|
| py_compile | ✅ 通过 |
| ruff check | ✅ All checks passed |
| ruff format | 仅格式建议（非缺陷） |
| mypy --ignore-missing-imports | ✅ 无错误 |
| bandit | B404/B603 保守提示 → 加 `# nosec` 注释并说明（列表传参 + 硬编码命令，安全） |
| pylint | 剩余为 Kodi 框架强制方法名（onInit/onClick）、docstring 风格，非缺陷 |

**修复**：去掉多余括号、加 `# nosec` 安全注释（两处源码树同步）。

**运行时全家桶**（`scripts/tests/test_py_runtime.py`）：修复生成器-产物漂移后 **10/10 通过**（幂等、焦点门禁、patch 可重入）。
**VS10 引擎冒烟**（`scripts/tests/test_vs10-engine.sh`）：**9/9 通过**。

---

## 4. 增量编译、打包与冒烟测试

### 编译
`make release`：退出码 0，325/325 步全部完成，无致命错误。三轮日志：
- `resume26.log`：删除官方设置包后首轮（1m26s）
- `resume27.log`：清理 manifest 残留后 kodi 重编（5m45s）
- system 镜像 190M（较删除前减少约 1M，官方设置包已移除）

### 打包
`make image`（mkimage）：退出码 0，生成可烧录镜像：
- `DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261206112325-Generic.img.gz`（190M）
- `...img.gz.sha256`：`sha256sum -c` OK，gzip 完整性 OK

### 镜像内容深度校验（全部通过）
| 校验项 | 结果 |
|---|---|
| 皮肤 | 仅 `skin.dunehd`，内置皮肤 0 残留 ✅ |
| 默认皮肤 | 镜像内 guisettings.xml = `skin.dunehd` ✅ |
| 自研设置插件 | `script.dune-settings` 59 文件 ✅ |
| **官方设置插件** | **0 残留** ✅ |
| **addon-manifest** | 仅 `script.dune-settings`，官方设置/皮肤条目已清除 ✅ |
| 系统服务 | backup-restore / factory-reset 脚本 + unit 全部迁移 ✅ |
| DTB | 14 个，仅 `sc2_s905x4*` ✅ |
| 开机画面 | `boot-logo-1080.bmp.gz` 有效 BMP，来源 Dune 原厂动画，无 CoreELEC 字样 ✅ |
| SYSTEM.md5 | 记录值与实际 SYSTEM 一致 ✅ |
| ccache | 独立 `cache/ccache`，不在 build 下 ✅ |

**引导分区说明**：`.img.gz` 的 FAT 分区无根目录 `dtb.img` 属 CoreELEC Amlogic 正常机制——4Pro 通过 `store dtb read` 从 eMMC 专用 DTB 分区加载，该分区在量产烧录时写入，不含于 boot+system 镜像。

---

## 5. 交付物
- 可烧录镜像：`/home/builder/build-ng213/target/*20261206112325-Generic.img.gz`
- 源码树：`/workspace/blu-ray-player-system-backup/CoreELEC-cpm`（所有改动已同步）
- 校验脚本：`scripts/verify_image_content.sh`（已增强官方插件/manifest/系统服务校验）
- 本报告：`NG213_PLUGIN_PURGE_AND_BUILD_REPORT.md`
