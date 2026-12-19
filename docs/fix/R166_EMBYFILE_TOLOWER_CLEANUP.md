# R166 EmbyFile.cpp 未使用辅助函数清理

## 背景

R165 合并回执 `docs/audit-R165-merge-and-rebuild-20261219.md` 记录：本轮自研源码在编译期产生 1 个新增警告 `EmbyFile.cpp:24 ToLower defined but not used`。该函数在 `xbmc/filesystem/Emby/EmbyFile.cpp` 中没有调用点，仅被编译器优化掉，不影响功能与 ABI。

## 修复内容

- 从 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch` 的 `EmbyFile.cpp` 新文件段移除未使用的 `ToLower()` 函数。
- 同步移除仅为该函数引入的 `<algorithm>`、`<cctype>` 头文件。
- 更新新文件 hunk 行数：`@@ -0,0 +1,332 @@` → `@@ -0,0 +1,324 @@`。

## 验证

- `EmbyFile.cpp` 段单独提取后 `patch -p1 --dry-run` 通过；统计新文件行数 324，与 hunk 一致。
- `scripts/smoke-test-dune`：`PASS=282 FAIL=0 SKIP=112`（当前工作树未放置构建镜像，112 条镜像级判据为 SKIP；源码/脚本类判据全部通过）。

## 说明

- beta68 产物基于 R165 源码构建，本次仅清理未使用函数，不改变运行行为与 ABI；下一次 clean build 将不再出现该警告。
- 待下一轮 WB clean build 后可复核编译日志确认该警告消失。
