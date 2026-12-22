# tools/emby-r146 — 原生 Emby 补丁的单文件编译检查

配合 `docs/wb-handoff-R147-native-emby.md` §1.3 / §3.3 使用：在**没有整包构建**的情况下，
用 Kodi 真实的 armv8a 交叉编译参数，单独编译「补丁改到的每一个 .cpp」，提前抓出
R146 那种「只加了几行就栽在缺失 include 上」的低级错误。

## 工具

### `compile_check.py`

受检文件集合**由补丁自动推导**：解析补丁里的 `+++ b/<path>` 行，凡 `.cpp` / `.c` 一律纳入
编译检查，非 C/C++ 文件（`.h` / `.xml` / `.po` / `CMakeLists.txt`）逐条打印跳过原因，
不做静默跳过。任一受检 C/C++ 文件因源码缺失或 `compile_commands.json` 没有可用模板而
被跳过、任一编译失败、或成功编译数为 0（`0/0` 假通过）时，脚本返回非零。以后任何补丁
改到的 cpp 都会自动纳入，不用手工维护名单。

编译模板**按目录从 `compile_commands.json` 里取**，不是统一拿 `CurlFile.cpp` 的模板
（`xbmc/settings`、`xbmc/application` 的 flags 与 `xbmc/filesystem` 不同）：

| 情况 | 模板选择 |
| --- | --- |
| 编译数据库里已有该文件 | 同文件条目（最准） |
| 同目录有兄弟文件 | 同目录条目 |
| 该目录完全没有条目 | 目录最接近的条目 + 追加 `-I`（本文件目录 + 源码根 + `xbmc/` 根） |

匹配一律基于「相对源码根的路径」而非绝对路径，因此受检树与构建树不是同一份时
（`--kodi-src` 指向另一棵打了补丁的树）也能挑到正确的模板，模板里指向构建树的
`-I` 前缀会自动改写成受检树。

命令改写对 `-c` / `-o` 的位置不做假设（CMake 常见 `-o` 在前 `-c` 在后），统一按下标查找；
`compile_commands.json` 的 `file` 字段允许相对路径（相对该条目的 `directory` 解析）。

产物一律写到 `--outdir`（默认 `build/emby_r146_obj`），**不污染 build 树**；
`-MF` 也会一并重定向。

## 用法

```bash
# 默认：检查 kodi-102-native-emby.patch 改到的所有 cpp
python3 tools/emby-r146/compile_check.py

# 指定补丁（可重复）
python3 tools/emby-r146/compile_check.py \
    --patch projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch \
    --patch projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch

# 手工指定文件（覆盖补丁推导）
python3 tools/emby-r146/compile_check.py --files xbmc/settings/MediaSettings.cpp

# 检查另一棵打了补丁的源码树（模板与 -I 会自动指向受检树）
python3 tools/emby-r146/compile_check.py --kodi-src /path/to/patched-kodi-tree

# 构建目录不在默认位置时
python3 tools/emby-r146/compile_check.py --build-dir <含 compile_commands.json 的目录>
```

参数：

| 参数 | 含义 |
| --- | --- |
| `--repo-root` | 仓库根，默认取本文件的上两级 |
| `--build-dir` | 含 `compile_commands.json` 的 Kodi 构建目录，默认自动发现 |
| `--kodi-src` | 已应用 patch 的 Kodi 源码根，默认从 `--build-dir` 回推 |
| `--source-dir` | 解析相对文件名的基准目录，默认同 `--kodi-src` |
| `--outdir` | 目标文件输出目录，默认 `build/emby_r146_obj` |
| `--patch` | 受检补丁，可重复；默认 `kodi-102-native-emby.patch` |
| `--files` | 手工指定受检文件，可重复，覆盖补丁推导 |

退出码：`0` 全部通过 / `1` 有编译失败、受检 C/C++ 被跳过或 0 条编译 / `2` 环境或参数错误。

### `compile_check_all.sh`

构建后门禁（R154/R155/R203/R207/R209/R211）：从 `sources/kodi/kodi-e0614*.tar.gz` 解出干净权威基线，
依次 `patch -p1 --fuzz=0 --batch` 应用七个内置补丁：
`kodi-101.50-builtin-fastvfs`、`kodi-102-native-emby`、`kodi-105-video-nav-info-click`、
`kodi-106-r203-concert-musicvideo`、`kodi-107-r207-concert-rules`、
`kodi-108-r209-volume-percent`、`kodi-109-r211-fastvfs-iso-stream`；
确认无 `.rej/.orig` 后，用构建目录的 `compile_commands.json` 对补丁改到的全部 cpp 做编译检查；
产物写入临时目录，不污染仓库与 build 树。缺少基线 tar 或构建目录时 exit 3（ci-local 记 SKIP）。
官方完整构建补丁序列还包含 `103-dv-l5`、`104-dovi-rpu` 与 `dovi-cmv40-compat`，对应门禁见
`compile_check_dvl5.sh` 与 WB 构建回执。

```bash
bash tools/emby-r146/compile_check_all.sh
```

已接入 `scripts/ci-local.sh` 的 `compile-check-all` 步骤，并由 `scripts/smoke-test-dune` 断言其
`--fuzz=0` 多补丁顺序、`.rej/.orig` 检查与 0/0 拒绝逻辑。

## 前提

- 需要一份**已应用补丁**的 Kodi 源码树，以及同一次构建产出的 `compile_commands.json`。
  两者路径由 `--kodi-src` / `--build-dir` 指定，不写死绝对路径。
- `compile_commands.json` 里的交叉工具链路径必须是**当前机器上仍然有效**的
  （换机器/换构建目录后需重新确认）。

## 已知限制

- 头文件本身不进编译检查，靠引用它的 `.cpp` 传递覆盖；`.h` 里若有语法错误，
  只要有对应 `.cpp` 被编译就会暴露。
- 只做编译（不链接），链接期才暴露的问题（缺符号、重复定义）不在覆盖范围内。
- 依赖编译数据库的完备性：某个目录完全不在 `compile_commands.json` 里时，
  会退化为「最近似目录」的模板，flags 可能有偏差（输出里会注明用的是哪种模板）。

---

## 宿主侧离线单测（mock_emby.py + client_test.cpp + run_tests.sh）

对应 `docs/wb-handoff-R147-native-emby.md` §3.2 的检测缺口：上面 `compile_check.py` 只编译不
运行，本套测试用 **stub Kodi 层 + 真实 EmbyClient.cpp** 跑出运行时行为，无需真机/整包构建。

### 文件

| 文件 | 职责 |
| --- | --- |
| `mock_emby.py` | 本地 HTTP/1.1 mock 服务（标准库）。按 userId / itemId / 用户名切换场景：登录成功/401/缺字段、分页正常/忽略 StartIndex、PlaybackInfo 本地/外部 https、坏 JSON、非对象 JSON、>32MB 响应；`/__stats` 记录请求次数供断言。端口由 `EMBY_MOCK_PORT` 传入（0=随机高端口），便于手工调试。 |
| `client_test.cpp` | 测试驱动。编译进真实 `EmbyClient.cpp`，用 stub `XFILE::CCurlFile` 把 HTTP 映射到 mock；自带断言框架，打印期望/实际值，退出码 0/1。 |
| `stubs/` | Kodi 最小 stub 头：`URL.h`（含 `Encode`）、`filesystem/CurlFile.h`（libcurl 传输）、`utils/{StringUtils,SystemInfo,log}.h`。不依赖 `CFile`/`IFile`/`CServiceBroker`/settings/RingBuffer/DNS 缓存等 Kodi 内部设施。 |
| `run_tests.sh` | 编排：定位 EmbyClient.cpp + rapidjson → 宿主 g++ 编译 → 起 mock → 跑测试 → 汇总退出码。 |

### 怎么跑

```bash
# 单独跑（需要已打补丁的 Kodi 源码树 + rapidjson 头文件；缺失则 exit 3=SKIP）
bash tools/emby-r146/run_tests.sh
# 手工调试：手动起 mock（打印 PORT=<n>），再按该端口跑 client_test
EMBY_MOCK_PORT=18988 python3 tools/emby-r146/mock_emby.py
# 指定源码/头文件路径
EMBY_SRC_DIR=/path/to/patched/kodi EMBY_RAPIDJSON_INCLUDE=/path/to/rapidjson/include \
  bash tools/emby-r146/run_tests.sh
```

`ci-local.sh` 通过 `run_step emby-r146-tests bash tools/emby-r146/run_tests.sh` 接入；
依赖缺失时脚本 exit 3，ci-local 记作 SKIP 不阻断。

### 覆盖场景（2026-12-22 本地实测 PASS=99 FAIL=0）

登录成功取 token/userId/serverName、401 文案、登录响应缺字段；分页正常 2 页取全 205 条、
服务端忽略 StartIndex 时仅翻 2 页即退出且重复页不落入结果（R147 `lastFirstId` + R148 丢弃保护）；
整页对象全无 Id 时只请求 1 页即退出；PlaybackInfo 本地 path / 外部 https path 两分支；
坏 JSON / 非对象 JSON / >32MB 响应 / 字段缺失不崩；数值边界（double 布尔、超大整数/浮点、
数字字符串、非法字符串、INT_MAX/INT64_MAX 钳制）；ScheduledTasks、ByIds、WebSocket 连接与消息解析
（R197/R168 等后续回归，最终断言数以脚本实测为准）。

断言"确实会失败"：把 401 文案期望值临时改为 `WRONG-EXPECTED-TEXT` 后重跑，应出现 `FAIL=1`
并打印 expected/actual，恢复后回到 `PASS=99 FAIL=0`。

### 已知限制

- 必须用宿主 g++（c++17）+ libcurl（>=7.83）+ Python3；不是交叉工具链编译。
- 只跑真实 `EmbyClient.cpp`；`EmbyService.cpp` 的 isExternal 分支（依赖 settings/GUI）不在范围内，
  local/remote 分支在客户端层以「解析出的 path/protocol 正确」断言。
- 需要一份已打补丁的 Kodi 源码树 + rapidjson 1.1.0 头文件；两者都在 `build.*/` 下、
  未入库，干净克隆里需先构建或显式指定路径。
- rapidjson 1.1.0 在 GCC 13 下有 `std::iterator` 弃用警告，不影响行为。
