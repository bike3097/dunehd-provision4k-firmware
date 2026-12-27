# R263 / beta108：全量代码审计与公共模块收口

- 日期：2026-12-27
- 基线：`ea357d3cdd`（beta107 WB 回执回填后）
- 分支：`coreelec-21-cpm`
- 目标版本：`1.0.1R1beta108`（源码修复，未 WB 构建）
- 审计范围：自研插件/脚本/皮肤/系统工具、原生 Emby/FastVFS 自研 C++、上游修改的 Kodi 32 个内置补丁与相关脚本、XML/配置/门禁脚本。

## 一、审计口径

按项目代码规范执行：单一职责、公共逻辑收口为公共模块、命名/格式统一、无死代码/未使用变量/未使用导入、无静默失败、无散落硬编码敏感信息、所有门禁使用真实工具且不以 SKIP 冒充通过。第三方安装源码（skin-deps、emby/jellyfin 上游 addon、tinyxml2/rapidjson/fmt 等）按第三方边界仅做语法/解析检查，不作为本项目修复项；跨独立部署单元的必要重复（例如 audio-hotplug 与 webserver-selfheal 的启动自愈 XML 读取）保持隔离，避免互相 import 造成启动耦合。

## 二、工具与覆盖

| 维度 | 覆盖对象 | 结果 |
|---|---|---|
| Python 全家桶 | `scripts/lint-scope.txt` 52 个自研 `.py`（含 state_store / skin / 系统脚本 / 测试） | py_compile、pyflakes、flake8（100 列）、pylint E/W、black、mypy 全通过；ruff F,E9 通过 |
| Shell 全家桶 | lint-scope 65 个自研/上游修改脚本（含 R261 修改的 smp-affinity.sh） | bash -n、dash -n、shellcheck `-S warning` 全部 0 告警；smp-affinity.sh 原 2 条 warning 已修 |
| C/C++ 静态 | 自研 `wait-time-sync.c`；自研 Emby/FastCurlFile/StreamFast C++；上下文内上游 Kodi 补丁 | cppcheck、clang-tidy 对 C 门禁 0 告警；Emby/FastVFS 自研 C++ cppcheck 0 error / 0 warning（另 15 条 style 建议为非缺陷算法/作用域建议）；32 补丁零 fuzz 应用 |
| ASan/UBSan | `wait-time-sync.c` 参数矩阵 8 组 | host gcc ASan+UBSan 通过；aarch64 交叉 gcc + qemu-aarch64 ASan+UBSan 8 组通过（使用本机 crossroot 工具链包装，`SKIP=0`） |
| XML 全家桶 | 88 个自研 XML（dune-control / dune-features / emby4 / jellyfin / skin.bluray / 设备文件系统）+ FilteredMovies 10 补丁后的 8 个 XML | lxml 禁外部实体全量解析 0 失败；ElementTree 良构通过；无重复属性/坏实体 |
| kdk / 皮肤 | skin.bluray `2.0.0~rc175` | `verify-kdk --strict`：kdk 3.4.0 / Kodi omega，errors=0 warnings=0 muted=0；skin_audit 全通过；verify-skin-clean PASS；skin_button_contract 78 checks PASS |
| 插件源码 | FilteredMovies 1.6.8（10 个官方补丁 + 15 Python + 8 XML + 单测） | `verify-addon-filteredmovies --tarball` 全通过；Python 语法/pyflakes/ruff F,E9/XML 全通过 |
| 补丁与 DTB | 32 个 Kodi 内置补丁；DTB `dtb.img` 与单板 DTB | 在干净 `kodi-dune` 基线（`xbmc-e0614d7a...`）按序 `patch -p1 --fuzz=0 --batch` 32/32 通过，0 `.rej/.orig`；DTB 字节一致、R219 六属性反编译核验通过 |
| 独立编译检查 | 32 补丁改动的 47 个 `.cpp/.c`（以本机可用头文件与 compile database 模板） | 19/47 通过（含 EmbyClient/File/Library/Service/GUIDialogEmby、FastCurlFile、File、StreamFast/FastVFSCompat、ScreenshotAML、BitstreamIoWriter、GUIBaseContainer、SettingsValueXmlSerializer 等）；其余 28 个仅因宿主缺 libav/libinput/libcdio/dbus/Python 开发头或 libcurl<7.83 无法编译，非源码错误，WB 完整交叉构建树复核 |

## 三、发现并修复

1. **R263-1 自研脚本门禁缺口 + shellcheck 告警**：`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh` 未登记在 `lint-scope.txt`；shellcheck 报 `SC2034`（未使用 `SMP` 变量）与 `SC2044`（`for action in $(find ...)` 易受空白/路径分割影响）。删除死变量，改为 `find ... | while IFS= read -r action` 管道遍历；保留 `dirname` 父目录定位与 `2>/dev/null || true` 静默写失败语义。已加入 lint-scope 与 R263 smoke 回归。
2. **R263-2 dune-control 状态落盘逻辑四处重复（pylint R0801）**：`emby_rules.py`、`emby_writeback.py`、`live_assistant.py`、`player_memory.py` 均复制 `mkstemp + fchmod 0600 + json.dump + fsync + os.replace` 与目录创建逻辑。新增公共模块 `state_store.py`：
   - `default_path()` 统一 `DUNE_SETTINGS_DIR` 与整文件环境变量覆盖；`emby_rules` 保持 `DUNE_EMBY_RULES_FILE` 覆盖，`player_memory/live_assistant` 共用默认目录；
   - `load_json()` 统一缺失/非法 JSON 的默认值降级；
   - `save_json()` 统一 0700 目录、0600 文件、fsync、原子替换与失败临时文件清理。
   四个模块改为调用公共模块，删除重复代码；`service.py` 三个播放结束回调收口为 `_finish_playback()`；`package.mk` 安装清单、`lint-scope.txt`、smoke 与 test_p1 加载路径同步。JSON 字段、文件名、权限、返回值语义保持兼容。
3. **R263-3 皮肤审计脚本重复实现 include 展开**：`scripts/skin_button_contract.py` 复制了 `scripts/skin_xml_expand.py` 的 `$PARAM[...]` 替换/递归 include 展开逻辑。按钮契约脚本改为 `from skin_xml_expand import expand_node, load_defs`，删除本地 `_sub_params/_expand_node/_load_include_defs/_PARAM_RE` 与未使用 `copy/re` 导入；78 项按钮契约不变。
4. **R263-4 补丁 104 独立编译缺 `<cstddef>`**：`xbmc/utils/BitstreamIoWriter.h` 使用 `size_t` 但仅包含 `<vector>/<cstdint>/<type_traits>`；在无预编译头的独立编译中报 `size_t` 未声明。已在 `kodi-104-fix-dovi-rpu-writen-uint64.patch` 增加头文件 hunk（`#include <cstddef>`，并保持头文件顺序整洁），补丁仍包含原 `write_n<uint64_t>` 显式实例化。干净基线应用与 `BitstreamIoWriter.cpp` 独立编译通过。

## 四、硬编码与重复边界说明

- 全量自研源码扫描未发现写死公网/内网 IP、Token、访问密钥、个人凭据；`webserver-selfheal.py` 的 `WS_DEFAULT_PASSWORD = "kodi"` 为 CoreELEC 既有机型默认自愈常量，本次未改产品语义。
- 状态目录、文件名、轮询/延迟阈值均保留在模块常量或公共 `state_store`，硬件 sysfs/procfs 路径作为具名只读常量集中维护；不存在在业务分支中反复散落的魔法字符串。
- 剩余 `pylint R0801` 报告为：独立部署的自愈脚本之间必要重复（audio-hotplug / webserver-selfheal）、测试夹具重复（FilteredMovies 测试之间）以及通用 fd 清理/小段样板；业务状态持久化重复已通过 `state_store` 消除，未以关闭 lint 或静默 ignore 掩盖问题。

## 五、边界与未完成项

- 本机不是 WB 完整构建机：没有权威 Kodi 交叉编译产物与全部开发头文件，`tools/emby-r146/compile_check_all.sh` 在本机仍按设计返回 SKIP；已用干净 `kodi-dune` 基线完成 32 补丁零 fuzz 应用与 19 个可编译单元检查，**WB 构建 beta108 时必须重新执行官方 `compile_check_all.sh`（32 补丁、47/47）**。
- 本机无 Ant/JDK 的 ant 可执行文件，XML 的 kdk strict、lxml/ElementTree、skin_audit、verify-skin-clean、button contract 已全部通过；WB 构建机执行 Ant `validate audit kdk lint` 复核。
- beta108 为源码审计修复，尚未 WB 构建与真机验收；此前 beta107 仍为最新已构建镜像。beta108 WB 构建与真机验收清单见 `docs/wb-followup-R263.md`。

## 六、结论

本轮未发现功能性阻断缺陷；修复了 1 个脚本门禁缺口与 2 条 shellcheck 告警、1 处 dune-control 状态存储重复实现、1 处皮肤 XML 展开重复实现、1 处上游补丁头文件缺失；自研 Python/Shell/C/C++/XML/kdk/ASan+UBSan、FilteredMovies 插件、32 补丁零 fuzz 与 DTB 门禁全部通过。待 WB 完成 beta108 完整交叉构建、官方 compile_check 与真机验收。
