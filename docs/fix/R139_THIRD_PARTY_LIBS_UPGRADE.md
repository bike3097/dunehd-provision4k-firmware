# R139 CoreELEC 第三方基础库升级（FFmpeg / OpenSSL / SQLite / libdovi）

本次只升级进入 Kodi 21.3 / Amlogic-ce / Dolby Vision 播放链的核心第三方库，并保持
`avdvplus` CPM/DV 定制、`ghfast.top` 镜像前缀与 Kodi 21.3 接口兼容；不改动无关基础系统库。

## 升级清单

| 库 | 升级前 | 升级后 | 说明 |
|---|---|---|---|
| FFmpeg（Generic / Amlogic-ce 通用包） | 8.1.2 | **8.1.4** | 8.1 分支最新补丁版；未跨到 9.1 大版本（见下） |
| OpenSSL | 3.2.6 | **3.5.10** | 3.5 LTS 分支最新补丁版；同步 LibreELEC 12.2 的 3.5 构建方式 |
| SQLite | 3.46.1 | **3.55.0** | 当前最新稳定版；适配 3.55 的 autosetup 构建系统 |
| libdovi | `d1abe0e...`（libdovi 3.4.0） | **保持 3.4.0** | 核对为最新标签（`d1abe0e27ff2c7ab3339614d06db9f8a058af6b2` = `libdovi-3.4.0`），无需升级 |

SHA256 均由下载的官方源码包实测并核对：

- FFmpeg 8.1.4：`8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac`
- OpenSSL 3.5.10：`809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03`
- SQLite 3.55.0：`1d9c4569215c99f8e8e1c4a8aa405a89105de45bb1ce010a6bfba9dfa74049e8`

## 兼容性处理

### FFmpeg 8.1.4
- `packages/multimedia/ffmpeg/package.mk`：更新通用包版本、SHA256；`PROJECT=Amlogic` 的
  rpi-ffmpeg 旧分支块保持不动，Amlogic-ce 仍走通用 8.1.4 源码。
- 8.1.4 上游改了 `cavsdec.c` 的 `init_get_bits8()` 调用位置，原有
  `0011-avcodec-cavs-fix-parser-pts-and-decoder-flags.patch` 的 `cavsdec.c` hunk 需要重基；
  保留补丁原意（CAVS 解析器/解码器 PTS 与帧标记修复），不删除任何修复项。
- 全套 14 个补丁（根目录 12 个 + `postproc` 1 个 + `libreelec` 1 个）在 8.1.4 源码上
  `patch -p1` 全部应用成功，无 reject；本机完整编译 `make -j2` 生成 libavcodec/libavformat/
  libswscale 等静态库通过（仅用于验证补丁树可编译）。
- 未升级到 FFmpeg 9.1：跨大版本会移除/改变 Kodi 21.3 与 avdvplus DV/CPM 补丁依赖的 API，
  当前 CoreELEC 21.3 播放链未做 9.x 适配；8.1.4 是同一 ABI/API 分支的安全补丁升级。

### OpenSSL 3.5.10
- `packages/security/openssl/package.mk`：更新版本与 SHA256，保留 ghfast 镜像 URL。
- 参照 LibreELEC 12.2（Kodi 22 已使用 OpenSSL 3.5.9）对齐 3.5 构建元数据：
  - 删除 `PKG_BUILD_FLAGS="+local-cc"`；
  - `PKG_DEPENDS_HOST="ccache:host"`、`PKG_DEPENDS_TARGET="autotools:host gcc:host"`；
  - `makeinstall_host()` 增加复制 `cert/cacert.pem` 到 `${TOOLCHAIN}/etc/ssl/cert.pem`；
  - 修正注释拼写 `comatibility` → `compatibility`。
- 选用 3.5 LTS 最新补丁 3.5.10（而非 3.6/4.x 非 LTS 大版本），与 Kodi 21.3 的
  OpenSSL 3 接口和 LibreELEC 12.2 已验证的打包方式保持一致。
- 原有 configure 选项（`shared threads no-ec2m ... no-static-engine`）在 3.5.10 上实测
  `Configure` 通过，`linux-aarch64` / `linux-armv4` 目标存在。

### SQLite 3.55.0
- 3.55 起上游构建脚本从 autoconf 切换到 **autosetup**（tarball 名仍为 `sqlite-autoconf-*`）：
  - 移除了 `--enable-dynamic-extensions`（loadable extension 默认开启）和 `--with-gnu-ld`
    （GNU ld 默认使用）；新 configure 对未知选项直接报错，因此从
    `PKG_CONFIGURE_OPTS_TARGET` 删除这两项，保留 `--disable-static --enable-shared
    --disable-readline --enable-threadsafe`。
  - `PKG_URL` 年份改为 `2026`。
- 3.55 的 `unixRemapfile()` 引入 `nReuse` 分支并改了 `osMmap()` 参数写法，导致原有
  `sqlite-01_map_populate.patch` 第一处 hunk 失效；已按 3.55 源码重基，仍为两处
  `MAP_SHARED` → `MAP_SHARED | MAP_POPULATE`，保留 CoreELEC 原有 mmap 预读优化语义。
- 本机用新版 configure + 重基补丁完成编译，`sqlite3` 可运行并返回 `3.55.0`。

### libdovi
- `projects/Amlogic-ce/packages/multimedia/libdovi/package.mk` 默认从源码构建固定 commit
  `d1abe0e27ff2c7ab3339614d06db9f8a058af6b2`，经 `git ls-remote` 核对就是 `libdovi-3.4.0`
  标签提交，已是当前最新版本；不修改，避免无意义版本变更破坏 DoVi RPU 解析。
- 仅当禁用 `BUILD_FROM_SRC` 时才使用的官方预编译回退版本仍为 3.3.1，不影响默认构建。

## 验证

- `bash -n`：4 个 `package.mk` 语法检查通过。
- SHA256：三个源码包实测值与 `package.mk` 一致。
- FFmpeg：全部补丁在 8.1.4 源码上应用成功；本机完整编译通过。
- SQLite：新 configure 参数通过；重基补丁编译通过；版本查询 `3.55.0`。
- OpenSSL：`Configure` 选项与目标检查通过；本机 `make -j2` 完整编译通过（生成 `apps/openssl`）。
- `bash scripts/smoke-test-dune`：**PASS=245 FAIL=0 SKIP=104**（无构建产物，镜像级判据 SKIP）。
- `bash scripts/verify-kdk --strict`：**errors=0 warnings=0**，PASS。

## 边界说明

- 当前环境没有 CoreELEC 完整交叉编译树/源码缓存，未执行最终固件编译与真机播放回归；
  需在构建机按 `PROJECT=Amlogic-ce` 重建 `ffmpeg`、`openssl`、`sqlite` 及依赖它们的
  `kodi` / 插件包，并在 Dune HD 设备上验证 4K/DoVi/TrueHD/流媒体与 8080 Web 服务。
- 未升级其余基础系统库（glibc/内核/alsa/bluez 等）和非播放链插件，避免超出本次
  “App 第三方 SDK + CoreELEC 核心第三方库”的升级范围。
