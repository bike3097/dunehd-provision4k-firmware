# 把 filteredmovies 集成进固件镜像：开发方案（rc127 / beta51）

> 目标：不再靠用户手工「从 zip 装」，`plugin.video.filteredmovies` 直接随镜像预装到
> `/usr/share/kodi/addons/`，开机即存在；皮肤那条 `System.HasAddon(plugin.video.filteredmovies)`
> 判定从"通常为假"变成"恒为真"，字幕键/音轨行自动走插件的 1112 选择器。
>
> 依据：仓库既有 `kodi-addon-tinyppi` 的打包范式（钉 commit + sha256 + `manual` 工具链 +
> `makeinstall_target` 拷进系统 addons 目录 + 加进 `kodi/package.mk` 的 `PKG_DEPENDS_TARGET`）。

---

## 一、设计口径

| 项 | 取值 |
|---|---|
| 包名 | `kodi-addon-filteredmovies`（放在 `projects/Amlogic-ce/packages/mediacenter/`，与 tinyppi 同级） |
| 版本锚点 | 钉 commit `e1f368afd1d55a0e9a9508497b9a0ccc90ce048d`（对应 Release v1.6.3） |
| 源码包 | `https://ghfast.top/https://github.com/forbxy/plugin.video.filteredmovies/archive/<commit>.tar.gz`，sha256 `d37a4f71…b04b`（直连与加速镜像两个来源哈希已比对一致） |
| 依赖 | 无 `script.module.*`，纯 stdlib；构建期只要 `toolchain Python3` |
| 安装路径 | `/usr/share/kodi/addons/plugin.video.filteredmovies/`（addon.xml 在根，Kodi 才认） |
| 裁剪 | 不装源码仓库里的 `.github/`、`dev/`、`CLAUDE.md`、`__pycache__` |
| 镜像体积 | 约 3.3 MB（含 resources 图与语言包） |
| 皮肤侧联动 | 无需改动。rc125 已写成互斥双路径，插件一旦存在即自动生效 |

## 二、变更清单

### P0 准备
- [x] P0-1 确认上游 commit 与归档 sha256（直连 GitHub 与 ghfast.top 两个来源哈希一致，避免构建机走加速镜像时校验失败）
- [x] P0-2 确认插件无第三方 python 依赖（只 import 标准库 + xbmc*），构建期不需要额外 `script.module.*`
- [x] P0-3 确认许可证为 GPL-2.0（`PKG_LICENSE` 与实际 LICENSE.txt 一致）

### P1 打包与集成
- [x] P1-1 新建 `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/package.mk`（钉 commit + sha256 + manual + makeinstall_target）
- [x] P1-2 `projects/Amlogic-ce/packages/mediacenter/kodi/package.mk` 的 `PKG_DEPENDS_TARGET` 追加 `kodi-addon-filteredmovies`
- [x] P1-3 `makeinstall_target` 里裁掉 `.github` / `dev` / `CLAUDE.md` / `__pycache__`

### P2 测试（本机可做的部分）
- [x] P2-1 新建 `scripts/verify-addon-filteredmovies`：校验 sha256 → addon.xml（id/版本/xbmc.python）→ 运行期契约（`select_subtitle`/`select_audio`/1112 选择器 XML）→ 全部 py 按 3.11 语法解析；拿不到包时退出码 2 = SKIP
- [x] P2-2 用本地归档跑通该脚本（离线）；再跑一次走网络的默认路径，确认两种入口都 0
- [x] P2-3 手工模拟 `makeinstall_target`（同样的 cp + rm 规则）落到临时目录，核对：addon.xml 在根、id/版本正确、13 个 py 文件、无 `.github`/`dev`
- [x] P2-4 `bash -n` 校验 `package.mk` 的 shell 语法（它本身就是被 source 的 shell）

### P3 全家桶复测与提交
- [x] P3-1 `skin_audit.py` 8 项全 PASS
- [x] P3-2 `ant -f verify/build.xml` BUILD SUCCESSFUL
- [x] P3-3 `scripts/smoke-test-dune` FAIL=0（新增 §30 三条：打包脚本字段 / kodi 依赖链 / 源码包体检）
- [x] P3-4 版本 `2.0.0~rc127` / `1.0.1R1beta51` + release-notes
- [x] P3-5 git 提交并推送 `coreelec-21-cpm`
- [x] P3-6 本文件逐项打钩

> 实施记录：`package.mk` 按 tinyppi 范式落地（钉 commit `e1f368a`、sha256 `d37a4f71…`、
> `PKG_TOOLCHAIN=manual`、装到 `/usr/share/kodi/addons/plugin.video.filteredmovies`），
> 已挂进 `kodi/package.mk` 的 `PKG_DEPENDS_TARGET`。新增 `scripts/verify-addon-filteredmovies`
> （踩到一个坑：package.mk 里 URL 是 `...archive/${PKG_VERSION}.tar.gz` 的 shell 拼接，
> 脚本取变量时须手动展开，否则拿到字面量 `${PKG_VERSION}` 导致 404 → 已修）。
> 冒烟新增 §30 三条。校验：audit 8 项全 PASS、ant BUILD SUCCESSFUL、smoke PASS=157 FAIL=0 SKIP=103。

## 三、做不到的部分（如实记录）

- **不能在 VM 里编整镜像**：无 root、无 `/dev/loop*`，`make image` 跑不了。所以"预装进镜像"这一步只到
  "打包脚本正确 + 源码包体检通过 + 依赖链已挂上"，真正的镜像产物要在构建机上出。
- **开机是否自动启用**：Kodi 对 `/usr/share/kodi/addons` 里的系统插件通常首次扫描即视为已启用，
  但这条只能上机确认。若发现是禁用态，皮肤那边的判定会退回原生窗口（不会白屏、不会报错），
  只需在「我的插件」里开一次。

## 四、上机验证点

1. 刷完机进「设定 → 插件 → 我的插件」，列表里直接有 **Filtered Movies 1.6.3**（不是"不兼容"灰条）；
2. 放片 → 点 OSD 字幕键：应直接弹 1112 选择器（因为 `System.HasAddon` 恒真，原生窗口那条分支不会走）；
3. 音轨行同样；
4. 若弹窗被播放页挡住，改法是在点击前加 `Dialog.Close(all,true)`（代价：选完不回播放页）。