# R169 Emby 全家桶检查修复 + kdk 皮肤全量清零

日期：2026-12-20
基线：`d0be55036e`（R168，分支 `coreelec-21-cpm`）
范围：
1. 原生 Emby C++ 全家桶：宿主/交叉语法编译、clang-tidy、cppcheck、宿主与 ARM ASan+UBSan、Emby 单测、补丁完整性。
2. kdk 皮肤全量检查与修复：清零 `kdk-ignore-file` 全文件静音，逐条修复真实/非法标签与冗余默认值。
3. Python 一套与仓内 C 套件：通过 `scripts/lint.sh -v` 全量复跑（Python 29 个文件 + Shell + C cppcheck/clang-tidy/ASan）。
4. 门禁加固、皮肤版本升级到 `2.0.0~rc141`、最终 smoke 全量复测。

## 一、Emby C++ 检查与修复

### 1.1 发现并修复的真实并发问题

`EmbyService` 的 `WatchServerScan` 独立线程每 2 秒调用 `SetActivity(SERVER_SCAN, ...)` 刷新扫描进度；但登录、同步和再次发起扫描时没有先停止旧 watcher，导致：
- 扫描运行期间触发登录/同步，旧 watcher 会把 LOGIN/SYNC 进度覆盖回 SERVER_SCAN；
- 再次请求扫描但 `RefreshLibrary` 失败时，旧 watcher 会把 FAILED 状态覆盖掉。

修复（`EmbyService.cpp`，补丁 `kodi-102-native-emby.patch` 重建）：
- `Process(LOGIN)` 开头调用 `StopServerScanWatcher()`；
- `Process(SERVER_SCAN)` 开头调用 `StopServerScanWatcher()`；
- `DoSync()` 开头调用 `StopServerScanWatcher()`；
- `LOGOUT` 原有停止逻辑保持不变。三处均带注释说明活动状态优先级。

### 1.2 全家桶结果

| 检查项 | 配置/命令 | 结果 |
|---|---|---|
| 补丁应用 | 干净基线 `/home/user/audit-kodi/emby-r168-base` 上 `git apply --check` | PATCH_OK（26 文件，3972 行） |
| 宿主 g++ 语法 | 5 个 Emby cpp，`-std=c++17 -Wall -Wextra -Werror -fsyntax-only` | 5/5 rc=0 |
| aarch64 交叉语法 | 交叉 g++ `--sysroot=/home/user/.local/crossroot -fsyntax-only`（含 `-Wall -Wextra -Werror`） | 5/5 rc=0 |
| clang-tidy | 5 个 Emby cpp，`clang-analyzer/bugprone/cert/performance/concurrency/portability`，header-filter Emby 目录 | 0 error；10 条 warning 全为 `bugprone-easily-swappable-parameters` 参数形状提示（EmbyClient 6、EmbyFile 1、EmbyService 2、其余 0），无内存/并发/功能告警 |
| cppcheck | 5 个 Emby cpp，`--enable=warning,style,performance,portability --inconclusive --std=c++17`，显式 `-D__GNUC__ -D__linux__ -DTARGET_POSIX -DTARGET_LINUX -D_GNU_SOURCE` | 退出码 0；日志中 Emby 路径 0 条，1002 行均为 Kodi 头文件既有 style 提示 |
| Emby 单测 | `tools/emby-r146/run_tests.sh`（真实 EmbyClient + mock Emby） | PASS=70 FAIL=0 |
| 宿主 ASan+UBSan | `-fsanitize=address,undefined`，`abort_on_error=1`，探测泄漏 | PASS=70 FAIL=0，stderr 0 行 |
| aarch64 ASan+UBSan | 交叉 g++ 静态 sanitizer + qemu-aarch64 | PASS=70 FAIL=0，stderr 0 行 |

说明：Emby 单测只编真实 `EmbyClient.cpp`，`EmbyService` 线程逻辑通过语法编译、clang-tidy、cppcheck 与源码审查覆盖，完整运行时仍需真机验证。

## 二、kdk 皮肤全量检查与修复

### 2.1 基线问题分布（总计 531 条 muted）

- Fonts 11 条：5 条 `fonts.obsolete-unicode`（fontset `unicode="true"`，Kodi 21 不解析）+ 6 条 `fonts.unused`；
- IDs 5 条：`ids.use-name`（`Window(10116)`、`Window(10000)` 数字窗口名）；
- XML Validation 515 条：494 条 `xml.redundant`（与 `Defaults.xml` 同值的冗余标签）+ 21 条 `xml.invalid-tag`。

### 2.2 修复内容

1. 删除 494 条冗余默认标签（button/label/progress/radiobutton 等），跨 56 个文件；Kodi 通过 `Defaults.xml` 默认样式继承，运行时等价。
2. 修复 21 处非法/错用标签，并按 Kodi 21 `GUIControlFactory` / `GUISliderControl` 语义纠正：
   - `Defaults.xml` slider：无效 `texturebg/lefttexture/midtexture/righttexture/thumbtexture` 改为 `texturesliderbar/texturesliderbardisabled/textureslidernib/textureslidernibfocus/textureslidernibdisabled` + `orientation=horizontal`；
   - `Includes.xml`：两处 progress 错用 slider 纹理改为 `texturebg`/`midtexture`；list 移除仅 grouplist 支持的 `itemgap`；
   - `DialogColorPicker.xml`：移除 panel 的 `itemgapx/itemgapy`；
   - `DialogMediaSource.xml`：edit 移除 `textcolor2`、`bordersize=2`、`bordertexture solid.png`；
   - `DialogSlider.xml`：移除 slider 不支持的 `texturesliderbarfocus`；
   - `Home.xml`：移除不存在的 `allowoverlay`；
   - `MyVideoNav.xml`：移除 button 无效 `padding`；image 无效 `<border>` 改为合法 `<texture border=... colordiffuse=...>focus.png</texture>`；
   - `SkinSettings.xml`：壁纸预览无效 `<border thickness>` 改为 `bordersize=2` + `bordertexture colordiffuse=...`；
   - `DialogPlayerProcessInfo.xml`：3 处 `Window(10116)` 改 `Window(playerprocessinfo)`；
   - `VideoOSD.xml`：3 处 `Window(10000)` 改 `Window(home)`；
   - `Font.xml`：5 个 fontset 全部移除过时 `unicode="true"`，并重写相关注释。
3. 移除 76 个 XML 文件（75 个 `1080p/*.xml` + `addon.xml`）的 `kdk-ignore-file` 全文件静音；仅在 `Font.xml` 对 6 个被外部依赖的兼容字体保留行级 `kdk-ignore: Fonts`：
   - `font23_narrow`、`font32`：TinyPPI overlay 精确依赖；
   - `font12`、`font12_title`、`font13_title`、`font24_title`：CoreELEC 设置插件窗口引用。
4. 皮肤版本升至 `2.0.0~rc141`，同步 `addon.xml`（version + news）、`files/changelog.txt`、`package.mk` 与 smoke 版本断言。

### 2.3 kdk 结果

| 阶段 | 结果 |
|---|---|
| 清理前基线 | errors=0 warnings=0 muted=531（全部靠 ignore 遮蔽） |
| 清理后最终 | **errors=0 warnings=0 muted=6**（仅 6 条有理由的字体行级静音） |
| 按钮契约 | `scripts/skin_button_contract.py` PASS（78 checks） |

## 三、Python 与 C 套件、门禁加固

- Python（`scripts/lint.sh -v`，29 个白名单文件）：py_compile / pyflakes / flake8 / pylint / black / mypy 全部通过；本轮未发现需修改的 Python 源码。
- Shell：bash -n / dash -n / shellcheck 全部通过。
- C 套件：lint-scope 的 `wait-time-sync.c` 通过 cppcheck、clang-tidy、宿主 ASan+UBSan 8 组、aarch64 交叉 ASan+UBSan 8 组；Emby C++ 单独见第一节。
- `scripts/smoke-test-dune`：
  - 新增 R169 守卫：禁止 `kdk-ignore-file` 回流、禁止旧式无效标签回流、校验 progress 纹理标签、fontset unicode 属性与行级静音不超过 6 条；
  - 新增 EmbyService watcher 注释回归 token；
  - 同步三条陈旧判据以适配 kdk 去重后的合法继承：焦点底块由 `Defaults.xml` 三类默认控件 + 至少 40 处显式引用共同校验；Arial Unicode MS 别名不再要求过时 unicode 属性；ExtendedProgress 的 `midtexture` 允许由 `Defaults progress` 继承并校验 Defaults 确实提供。

## 四、最终门禁结果

| 检查 | 结果 |
|---|---|
| `PATH=... AARCH64_SYSROOT=... bash scripts/lint.sh -v` | **FAIL=0 SKIP=0**（Python 全过、Shell 全过、C 全过、kdk errors=0 warnings=0 muted=6） |
| `bash scripts/smoke-test-dune` | **PASS=284 FAIL=0 SKIP=112**（112 条为无构建镜像的镜像级判据 SKIP） |

## 五、变更与新增文件（81 个）

- 皮肤（78 个）：`packages/mediacenter/kodi-theme-bluray/files/1080p/*.xml`（75 个窗口/配置/包括文件）、`files/addon.xml`、`files/changelog.txt`、`package.mk`（版本 rc141）；
- Kodi 补丁（1 个）：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（EmbyService watcher 修复）；
- 门禁（1 个）：`scripts/smoke-test-dune`；
- 报告（1 个）：`docs/audit-R169-emby-kdk-full-toolchain-20261220.md`（本文件）。

## 六、限制与真机验收项

- 本环境无固件构建镜像，未执行真实编译/刷机；kdk 去重与原样式等价依赖 Kodi 21 `Defaults.xml` 继承，需刷入 beta68 后真机确认：
  1. 设置页 6 分类、Emby 独立对话框、登录/同步/扫描进度与按钮焦点链正常；
  2. 扫描运行中切换登录/同步不再出现进度状态被扫描 watcher 覆盖或回跳；
  3. slider/progress/image 修复后播放页、设置页、壁纸预览、海报焦点框外观无异常；
  4. 中文与旧的 `Arial Unicode MS` fontset 无 Fontset not found 警告。
- clang-tidy 剩余 10 条参数易混形状提示为可接受静态警告，不影响功能。
