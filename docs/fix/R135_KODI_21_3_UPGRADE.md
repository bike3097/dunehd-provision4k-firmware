# R135 Kodi 21.2 → 21.3 源码对齐与补丁核验

## 结论

- 上游官方 `xbmc/xbmc` 的 `21.3-Omega` 标签已确认存在：commit `a3a448d26b8d560a65655dab2cd122994dc4e146`。
- 官方 21.3 源码归档已拉取到本机校验（未入库）：
  - 文件：`xbmc-21.3-Omega.tar.gz`
  - 大小：约 40 MB
  - SHA256：`a60afcb556e4a00cb19fc35b7e77758107c9a8096c6ce9b66af5f92396be31aa`
  - 连续两次从 GitHub 官方 archive URL 下载，SHA256 与字节完全一致。
  - 归档内 `version.txt`：`VERSION_MAJOR 21` / `VERSION_MINOR 3` / `VERSION_CODE 21.3.0` / `ADDON_API 21.3.0`。
- 通用包 `packages/mediacenter/kodi/package.mk` 已从 `21.2-Omega` 升级为 `21.3-Omega`，同步更新 `PKG_SHA256` 为 `a60afcb556e4a00cb19fc35b7e77758107c9a8096c6ce9b66af5f92396be31aa`。
- **实际固件 Amlogic-ce/Amlogic-ng 构建并不走通用 kodi 包**，而是走项目覆盖包 `projects/Amlogic-ce/packages/mediacenter/kodi/package.mk`：
  - 来源：`avdvplus/xbmc` 分支 `aml-4.9-21.3-cpm`
  - 固定 commit：`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`（当前远端该分支 HEAD 即此 commit）
  - SHA256：`a4dc38e5e4b1582991dea7e8031cd4e4d5722855173b99a6d98c61a4b371d3b5`（已重新下载归档实测一致）
  - 实测 `version.txt` 已是 `VERSION_MINOR 3` / `VERSION_CODE 21.3.0` / `ADDON_API 21.3.0`
  - 该分支包含 Amlogic DV / CMv4.0 / libdovi 定制，不可直接用官方 tag 替换；故项目包保持该 commit，仅补注释锁定 21.3 版本线。

## 补丁兼容性核验（离线，针对已拉取的 21.3 源码）

- 通用包 `packages/mediacenter/kodi/patches/*.patch` 共 20 个：按 `scripts/unpack` 的字母顺序、用 `patch -p1 -F 3` 依次应用到官方 `21.3-Omega` 源码，**20/20 全部成功，无 .rej，无失败**。
- `projects/Amlogic-ce/patches/kodi/*.patch` 与 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/*.patch` 共 3 个（libdvd 警告、字体 OTF、DoVi CMv4.0 兼容）：应用到 avdvplus `21.3-cpm` 源码，**3/3 全部成功**。
- 关键补丁落点抽查：
  - `kodi-100.09` 的 `LEAddonHook` 调用与 `AddonManager` 启停 hook 均已进入；
  - `kodi-100.30` 的 `/usr/bin/environment-setup` 刷新在安装/卸载后均生效；
  - `kodi-100.32` 的 LibreELEC 仓库已写入 `version.txt` 的 `ADDON_REPOS`。

## 回归锁定

- `scripts/smoke-test-dune` 新增 30d 两项断言：通用包 `21.3-Omega`+SHA256、Amlogic-ce 项目包 `avdvplus 21.3-cpm` 分支/commit 锁定。

## 未完成项（需构建机）

- 当前沙箱仅源码快照，无完整 CoreELEC `sources/`、`target/` 构建树和 `builder` 环境，未执行 `scripts/build-dune-dual` 重新出包。
- 在构建机执行增量构建后，用 `scripts/build-dune-dual` 校验 tar/img.gz/DTB/SHA256，并在真机核对 Kodi 版本号（系统信息 / 关于页应显示 21.3）。
- 说明：当前沙箱访问 `ghfast.top` DNS 失败，但 GitHub 官方源可直连；若构建机镜像不可用，可直接从 GitHub 拉取对应归档放入 `sources/kodi/`（SHA256 已锁定）。
