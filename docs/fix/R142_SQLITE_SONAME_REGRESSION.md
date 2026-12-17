# R142 SQLite 3.55.0 SONAME 回归修复（beta58 真机 Kodi 无法启动）

## 现象

2026-12-17 真机日志（beta58 / R141，SQLite 3.55.0）显示 Kodi 无法启动并持续重启：

```
/usr/lib/kodi/kodi.bin: error while loading shared libraries:
/workspace/blu-ray-player-system-backup/CoreELEC-cpm/build.DuneHD-Amlogic-ng.arm-21/toolchain/armv8a-libreelec-linux-gnueabihf/sysroot/usr/lib/libsqlite3.so:
cannot open shared object file: No such file or directory
```

- `kodi.service` 每 2 秒重启一次，日志内累计 88 次启动失败（exit 127）。
- `nfsdcld` 同样因同一路径加载失败。
- `boot-trace` 因 `kodi.bin` 始终不存活，一直停在循环中：`/flash` 保持 rw、无 M3/SUMMARY。
- 真机自检 v4.6 对“Kodi 进程缺失”只报 WARN，汇总仍为 `FAIL=0`，未阻止误判。

## 根因

R139 将 SQLite 从 3.46.1 升到 3.55.0。SQLite 从 3.48 起改用 autosetup 构建系统，**默认不写 SONAME**；旧 autoconf/libtool 构建会自动写 `libsqlite3.so.0`。

LibreREELEC/CoreELEC 交叉编译时，Kodi 链接命令会直接使用 sysroot 下的绝对路径
`.../sysroot/usr/lib/libsqlite3.so`。当该共享库没有 SONAME 时，链接器会把传入的绝对路径原样写进 `DT_NEEDED`，到了设备上该构建机路径不存在，动态加载器直接报错。`nfsdcld` 等其它链接 SQLite 的程序受同一问题影响。

上游 LibreELEC 已有同款修复：SQLite configure 增加 `--soname=legacy`，恢复历史 SONAME `libsqlite3.so.0`。

## 修复

1. `packages/databases/sqlite/package.mk`
   - `PKG_CONFIGURE_OPTS_TARGET` 增加 `--soname=legacy`；
   - 保留 R139 的 autosetup 参数清理与 mmap 补丁。

2. `packages/addons/script/dune-features/scripts/dune-selftest.sh`（v4.6 → v4.7）
   - `kodi.bin` 不存在且 `kodi.service` 为 `failed` / `activating` 或 `NRestarts >= 3` 时判 **FAIL**，不再只报 WARN；
   - 用户主动停止 Kodi（inactive、无自动重启）仍保持 WARN，避免误报。

3. `scripts/smoke-test-dune`
   - 源码级断言 SQLite `package.mk` 必须含 `--soname=legacy`；
   - 镜像存在 `kodi.bin` 时用 `readelf -d` 校验 `DT_NEEDED` 必须是 `libsqlite3.so.0`，禁止出现绝对路径或无版本号 `libsqlite3.so`。

4. 版本号 `1.0.1R1beta59`（R142），发布说明新增 beta59。

## 重建要求

`--soname=legacy` 改变了共享库 SONAME，**必须重编 SQLite 以及所有链接 SQLite 的消费包**（至少 `kodi`、`nfs-utils`/`nfsdcld`、Python/FFmpeg 等）：

- 推荐 clean 构建目录后全量重编，避免旧 `libsqlite3.so` 与已写死绝对路径的 `kodi.bin` 残留；
- 仅热替换 `libsqlite3.so.0` 无法修复 beta58 机器上已经带有绝对路径 `DT_NEEDED` 的旧 `kodi.bin`，必须重编 `kodi` 生成新二进制，或回刷旧版固件。

## 验证清单

- 源码/脚本：`bash scripts/lint.sh -v`、`bash scripts/smoke-test-dune`（本机无构建产物时镜像项 SKIP，源码项 PASS）；
- 构建机：`readelf -d build.../kodi.bin | grep libsqlite3` 应输出 `NEEDED ... [libsqlite3.so.0]`；
- 设备：`ls -l /usr/lib/libsqlite3.so*` 应存在 `libsqlite3.so.0`；`journalctl -u kodi` 无 `libsqlite3.so` 加载错误，`kodi.bin` 正常存活；
- 回归：`nfsdcld.service` 启动成功、`/flash` 收尾恢复 ro、boot-trace 出现 M3/SUMMARY。