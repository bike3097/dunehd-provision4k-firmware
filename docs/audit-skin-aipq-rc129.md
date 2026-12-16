# 皮肤 + AI PQ 插件复查与修复记录（rc129 / beta53）

## 审计范围

- 皮肤：`packages/mediacenter/kodi-theme-bluray`（80 XML / 129 info / 83 变量 / 411 include / 631 贴图 / 252 PO）
- AI PQ 插件：`packages/addons/script/dune-control`（default.py / dune_menu_log.py / 双语 strings.po）
- AI PQ 引擎：`packages/addons/script/dune-features/scripts/aipq-engine.sh`

## 发现与修复

- [x] **插件画质档位「标准」标签错误**：`VXP_PRESETS` 的 `standard` 复用 `#30200`，而 `#30200` 是对话框标题「画质档位（软件近似，非原厂 VXP）」，导致列表首项显示成标题；新增 `#30210`「标准 / Standard」并改绑。
- [x] **插件应用通知显示英文原始值**：`_pick_apply()` 通知把 `standard/low/middle/high` 原样拼接，中文界面显示英文 key；改为用所选档位的本地化 label（实测输出「标准 — 已应用」「低 — 已应用」）。
- [x] **aipq-engine.sh `--apply` 假成功**：节点缺失或 sysfs 写入失败时脚本仍返回 0，插件弹「已应用」但实际未生效；增加失败追踪（节点缺失/写入失败返回 1）、结尾 `&& ||` 逻辑改为 if/else 保证退出码透传。
- [x] **aipq-engine.sh `off` 残留缩放表**：`off` 只写 policy=0，之前 low/middle 写进 `pq_default` 的缩放值不会还原；off 时按首次基准 `pq_base` 还原 pq_default。
- [x] **aipq-engine.sh 基准校验/格式**：新增 `normalize_pq()` 校验恰好 10 个数字并截断数字，损坏的 `pq_base` 自动回退内置默认；修正缩放输出前导空格（`echo $scaled` 改带格式输出后需要 trim）。
- [x] **注释与内核事实对齐**：明确 4.9 内核 `aipq_set_policy` 为 0/1 策略选择而非硬开关；去掉「关闭由插件启用/禁用开关承担」的不实描述。
- [x] **皮肤复查结论**：`skin_audit.py` 8 项全 PASS（0 失败）；63 条 include 未声明参数 `key` 均为提示且全部 63 处调用都实际传参（Kodi GUIIncludes 将传入参合并后展开 `$PARAM`，不构成缺陷）；93 条 localize 提示均为内核字符串；颜色/焦点/返回键/确认键保持 R116/R117 审计结果。未改动皮肤文件，无需升版本。

## 复查测试（最终工作树）

- [x] `bash scripts/lint.sh`：`FAIL=0 SKIP=0`（Python：py_compile/pyflakes/flake8/pylint/black/mypy；Shell：bash -n/dash -n/shellcheck；C：cppcheck/clang-tidy/ASan/UBSan；kdk 全过）
- [x] `ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint`：BUILD SUCCESSFUL（ant lint 内跳过重复 kdk 属既有设计）
- [x] `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray`：8 项 PASS
- [x] `bash scripts/verify-kdk`：errors=0 warnings=0 muted=517
- [x] `bash scripts/smoke-test-dune`：`PASS=162 FAIL=0 SKIP=104`（镜像级判据 SKIP 与基线一致）
- [x] 插件模拟调用：`default.py` 加载中文 PO 后 VXP 列表显示「标准/电影/鲜艳/游戏/关闭」，AI PQ 列表显示「低/中/高」并正确标记当前档；通知为本地化中文。
- [x] aipq-engine mock SYSROOT：节点缺失 `--apply` 返回 rc=1；节点齐全时 low/middle/high 分别写入 `0 0 25 10 10 0 0 0 0 0` / `0 0 38 15 15 0 0 0 0 0` / `0 0 50 20 20 0 0 0 0 0`，off 恢复 policy=0 与原始 `0 0 50 20 20 0 0 0 0 0`，均 rc=0；损坏 `pq_base` 自动回退基准正常。

## 结论

皮肤与 AI PQ 插件均可正常加载和运行，静态检查、官方 kdk 校验与冒烟测试全部通过；未改版本号（皮肤 rc129 / beta53 / 插件 1.0.2）。
