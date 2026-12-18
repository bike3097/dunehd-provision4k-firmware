# R149 原生 Emby 静态/动态全家桶审计报告（2026-12-18）

- 仓库：`beta23-src` 分支 `coreelec-21-cpm`，基线 HEAD `7d2700510d`（R148）
- 补丁：`kodi-102-native-emby.patch`（21 文件，98786 bytes）；工作源码树：基线 + FastVFS 补丁 + R148/R149 Emby 补丁
- 环境：Ubuntu 22.04 x86_64；cppcheck 2.13.0、clang-tidy 14.0.0、gcc/g++ 11；本地解包 aarch64 gcc 11.4 交叉工具链 + qemu-aarch64 6.2 + arm64 libcurl；Python 3.12、shellcheck、kdk 3.4.0

## 一、发现与修复

| # | 级别 | 位置 | 问题 | 修复 |
|---|---|---|---|---|
| 1 | P1 正确性/健壮性 | `EmbyClient.cpp` `GetBool` | 对 `IsNumber()` 统一调用 `GetInt()`；RapidJSON 中 `1.0`/`1e2` 是 double，debug 断言触发、release 读 union 低 32 位得到错误布尔值 | 改为 `GetDouble() != 0.0`，并补 `1.0/0.0` 回归用例 |
| 2 | P1 健壮性 | `EmbyClient.cpp` `GetInt/GetInt64/GetDouble`；`EmbyFile.cpp` width | 服务端/URL 输入用 `atoi/atof`、未检查范围的 `double -> int/int64` 转换；超大 JSON 数值触发 UB 或实现相关截断 | 新增 `ClampDoubleToInt[64]`、`ParseIntString/ParseInt64String`、`strtod` 解析，统一钳制到 INT_MAX/INT64_MAX 并处理 ERANGE；width 限 1..3840 |
| 3 | P2 健壮性 | `EmbyLibrary.cpp` `ParseDate` | `sscanf("%d")` 解析服务端 ISO 日期，超长数字有溢出风险 | 改为固定宽度数字解析，严格校验分隔符/年月日；时间字段非法回落 0 |
| 4 | P2 健壮性 | `EmbyLibrary.cpp` 时长写入 | `runtimeTicks / 10000000` 直接 `static_cast<int>`，超大值截断 | 新增 `TicksToSeconds()` 钳制到 `[0, INT_MAX]`，用于 `CVideoInfoTag` 与流详情 |
| 5 | P2 正确性 | `EmbyClient.cpp` `GetItems` | 整页对象全缺 `Id` 时 `pageCount==200` 仍被当作满页，最多重复请求 500 次 | `pageItems.empty()` 时立即停止；补 `noid-user` 用例断言仅 1 次请求 |
| 6 | P2 安全/健壮性 | `EmbyClient.cpp` `GetPlaybackSources` | 用 `StringUtils::Format` 拼 `{"UserId":"{}"}`，userId 含引号可破坏 JSON | 改用 RapidJSON `Document/Writer` 序列化 |
| 7 | 清理 | `EmbyFile.h/.cpp` | 析构函数调用虚函数 `Close()`（clang-tidy `VirtualCall`）；`substr(0,n)` 自赋值（cppcheck） | 抽出 `CloseHandles()`，析构直接调用；改 `resize()` |
| 8 | 清理 | `EmbyClient/EmbyService` | cppcheck 报告可 `const`/可 `static` 成员及裸循环 | `Authenticate`/`BuildImageRequest` 加 `const`；`ClearStoredPassword`/`ClearSessionFile` 改 `static`；页面搬运改 `std::move` + `back_inserter` |
| 9 | 清理 | `EmbyClient.cpp` `ParseItem` | `tagline`/`studios` 用 `GetString()` 丢长度，遇内嵌 NUL 截断 | 按 `GetStringLength()` 构造字符串 |

## 二、检测结果（修复后）

| 门禁 | 范围 | 结果 |
|---|---|---|
| cppcheck `--enable=warning,style,performance,portability --inconclusive` | `xbmc/filesystem/Emby/*.cpp` | 0 条（经上述清理后无项目代码告警） |
| clang-tidy `clang-analyzer-*,bugprone-*,cert-*,performance-*` | Emby 4 个 cpp（真实 Kodi 头 + rapidjson/fmt/spdlog/tinyxml） | 0 条功能告警；仅剩 API 形状类 `bugprone-easily-swappable-parameters` 提示（非缺陷） |
| g++ `-Wall -Wextra -fsyntax-only` | Emby 4 个 cpp | 0 warning |
| 宿主 ASan+UBSan（g++ 11，`-fsanitize=address,undefined`） | `client_test` + 真实 `EmbyClient.cpp` + mock | PASS=54 FAIL=0，无 sanitizer 报告 |
| aarch64 ASan+UBSan（gcc 11.4 交叉 + qemu-aarch64 6.2） | Emby `client_test` 同上 | PASS=54 FAIL=0，无 sanitizer 报告 |
| aarch64 ASan+UBSan | `scripts/asan-aarch64.sh`（wait-time-sync.c 8 组参数） | PASS 8/8 |
| Python 全家桶：py_compile/pyflakes/flake8/pylint/black/mypy | 21 个自研 py | 全部 PASS |
| Shell 全家桶：bash -n/dash -n/shellcheck -S warning | 35 个自研 sh | 全部 PASS |
| kdk 3.4.0 | `packages/mediacenter/kodi-theme-bluray` | errors=0 warnings=0 muted=513 PASS |
| 补丁零 fuzz 应用 | 新基线 + FastVFS + 新 Emby 补丁 | 21 文件 `patch -p1 --fuzz=0` exit=0，树完全一致、无 .rej/.orig |
| Emby 离线单测 | `tools/emby-r146/run_tests.sh` | PASS=54 FAIL=0（原 36 + 18 条回归） |

## 三、测试与文档更新

- `tools/emby-r146/mock_emby.py` 新增 `types-user`（double 布尔、超大数、数字/非法字符串）与 `noid-user`（200 个无 Id 对象）场景。
- `tools/emby-r146/client_test.cpp` 新增 18 条断言：重复页丢弃后总数为 200、noid 仅请求 1 页、数值边界与钳制结果。
- `tools/emby-r146/README.md` 同步覆盖场景与 PASS=54。

## 四、未覆盖/后续

- 本机未重编整包镜像、未上真机；`EmbyLibrary`/`EmbyService` 的数据库、Kodi GUI/ServiceBroker 路径只做了编译 + 静态分析，未做运行时集成测试。
- aarch64 运行时测试使用 qemu 用户态；LeakSanitizer 在 qemu 用户态不可用（`detect_leaks=0`），内存越界/UBSan 已启用。
- `bugprone-easily-swappable-parameters` 为参数形状提示，无行为影响，未改动公开签名。
