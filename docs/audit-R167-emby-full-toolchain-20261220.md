# R167 Emby 源码全量静态检查与 Python 全家桶修复

日期：2026-12-20
范围：原生 Emby（FastVFS + 内置 Emby 服务）相关 C/C++ 源码、Emby/Jellyfin 服务 addon Python 脚本、仓库全部门禁 Python/Shell/C/皮肤检查。

## 检查对象与树准备

- 以 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch` 和 `kodi-102-native-emby.patch` 为唯一来源，在干净 Kodi 树 `/home/user/audit-kodi/kodi-dune` 上按 `patch -p1 --fuzz=0 --batch` 重新打补丁得到 `/home/user/audit-kodi/emby-r167`；两个补丁均 rc=0，无 `.rej` / `.orig`，检查树与当前提交的补丁一致。
- C/C++ 检查覆盖 Emby 全部 4 个实现文件：
  - `xbmc/filesystem/Emby/EmbyClient.cpp`
  - `xbmc/filesystem/Emby/EmbyFile.cpp`（含 R165 的 `ClassifyEmbyPath`）
  - `xbmc/filesystem/Emby/EmbyLibrary.cpp`
  - `xbmc/filesystem/Emby/EmbyService.cpp`
- Python 检查覆盖 `scripts/lint-scope.txt` 全量 29 个脚本（原 27 个自研脚本 + 本轮纳入的 `packages/addons/service/emby4/source/default.py` 与 `packages/addons/service/jellyfin/source/default.py`）。

## C/C++ 检查结果

| 工具 | 命令/配置 | 结果 |
|---|---|---|
| g++ 11 语法与告警 | `-std=c++17 -Wall -Wextra -fsyntax-only`，Kodi 头作为 `-isystem` 并补 `deps-headers` | 4 个 cpp 均 rc=0，0 warning |
| aarch64 g++ 11 交叉语法 | `--sysroot=/home/user/.local/crossroot` 与 `-DTARGET_POSIX -DTARGET_LINUX -D_GNU_SOURCE` | 4 个 cpp 均 rc=0，无输出 |
| cppcheck 2.13.0 | `--enable=warning,style,performance,portability --inconclusive --std=c++17` | Emby 4 个 cpp 自身 0 条；日志中的 style 提示全部来自 Kodi 第三方/系统头文件，不计入 Emby 缺陷 |
| clang-tidy 14.0.0 | `-checks='-*,clang-analyzer-*,bugprone-*,cert-*,performance-*,concurrency-*,portability-*'`，`--header-filter='.*xbmc/filesystem/Emby/.*'`，手工 `compile_commands.json`，额外 `--extra-arg=-isystem --extra-arg=/usr/lib/gcc/x86_64-linux-gnu/11/include` | 0 error；8 条 warning 均为 `bugprone-easily-swappable-parameters` 参数形状提示（EmbyClient.cpp:67/78/487/490/570、EmbyFile.cpp:30、EmbyService.cpp:63/558），无 `clang-analyzer` 功能告警、无空指针/越界/资源泄漏告警 |
| 宿主单测 | `tools/emby-r146/run_tests.sh`，`EMBY_SRC_DIR=/home/user/audit-kodi/emby-r167`，`EMBY_RAPIDJSON_INCLUDE=/home/user/audit-kodi/deps-headers/rapidjson/include` | `PASS=54 FAIL=0` |
| 宿主 ASan+UBSan | g++ `-O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer`；`ASAN_OPTIONS=detect_leaks=1:abort_on_error=1`、`UBSAN_OPTIONS=halt_on_error=1` | `PASS=54 FAIL=0`，sanitizer stderr 0 行 |
| aarch64 ASan+UBSan（qemu） | 交叉 g++ `--sysroot=/home/user/.local/crossroot -fsanitize=address,undefined -static-libasan -static-libubsan`；qemu `-L /home/user/.local/crossroot`；`ASAN_OPTIONS=detect_leaks=0:abort_on_error=1` | `PASS=54 FAIL=0`，sanitizer stderr 0 行 |

说明：

- Emby C/C++ 未发现功能性缺陷，未改动业务代码；R165 的 `ClassifyEmbyPath` 路径分类逻辑已在 clang-tidy / cppcheck / 双平台语法编译中覆盖，未发现网络调用、越界或未定义行为。
- ASan+UBSan 运行时单测覆盖 `EmbyClient.cpp` 真实源码与 mock Emby 服务端；`EmbyFile.cpp` / `EmbyLibrary.cpp` / `EmbyService.cpp` 依赖 Kodi 完整运行环境，本轮以 host + aarch64 语法编译、cppcheck、clang-tidy 静态检查覆盖。
- `beta23-src` 工作树没有 `build*` / `compile_commands.json` / `sources/kodi` 源码包，`tools/emby-r146/compile_check_all.sh` 在此环境无法执行实际构建；本轮以手工构造的 `compile_commands.json` 和真实 Kodi 头文件完成上述替代检查，未将 SKIP 记为 PASS。

## Python 全家桶检查与修复

执行：

```bash
PATH=/home/user/.local/bin:/home/user/.local/crossbin:$PATH \
AARCH64_SYSROOT=/home/user/.local/crossroot/usr/aarch64-linux-gnu \
bash scripts/lint.sh -v
```

结果：`FAIL=0 SKIP=0`

- `py_compile`：29 个 Python 文件全部通过
- `pyflakes` / `flake8` / `pylint`（`scripts/pylintrc`） / `black --check --line-length 100` / `mypy --ignore-missing-imports`：全部通过

修复内容：

1. `packages/addons/service/emby4/source/default.py` 与 `packages/addons/service/jellyfin/source/default.py` 原先未纳入 lint 范围，单独跑全家桶存在 `flake8 E128`、`pylint W0613 unused-argument`（`Monitor.__init__` 的 `args`/`kwargs`）以及 `black --check` 不通过。
2. 对这两个文件执行 `black --line-length 100` 规范化排版，并将 `Monitor.__init__(self, *args, **kwargs)` 改为 `Monitor.__init__(self, *_args, **_kwargs)`，不改变运行行为。
3. 将两个 Emby/Jellyfin 服务脚本追加进 `scripts/lint-scope.txt`，后续门禁会持续覆盖。
4. 修复后两个脚本的 pyflakes / flake8 / pylint / black / mypy 单独复测均通过。

## 门禁与冒烟复测

- `scripts/lint.sh -v`：`FAIL=0 SKIP=0`
  - Python 29 个全通过
  - Shell `bash -n` / `dash -n` / `shellcheck` 通过
  - C `cppcheck` / `clang-tidy` / 宿主 ASan+UBSan 8 组 / aarch64 ASan 8 组通过
  - kdk：`errors=0 warnings=0 muted=513`
- `scripts/smoke-test-dune`：`PASS=282 FAIL=0 SKIP=112`
  - 112 条 SKIP 均为当前工作树没有构建镜像/`kodi.bin` 导致的镜像级判据，未记为 PASS
  - 源码、脚本、补丁与 R164/R165/R166 回归判据全部通过。

## 变更文件

- `packages/addons/service/emby4/source/default.py`
- `packages/addons/service/jellyfin/source/default.py`
- `scripts/lint-scope.txt`
- `docs/audit-R167-emby-full-toolchain-20261220.md`（本报告）

## 遗留与后续

- Emby C/C++ 仅剩 8 条 `bugprone-easily-swappable-parameters` 风格提示，属于对外/内部函数参数同类型导致的形状建议，修改参数顺序会牵动调用方，本轮不改动，记录为可接受的静态分析提示。
- `EmbyFile/EmbyLibrary/EmbyService` 的运行时集成路径仍需在真机或完整 Kodi 构建环境中复核；本轮检查结论基于当前补丁树源码与现有宿主单测。