# R132 AI PQ 插件 Python 全家桶检查与修复（dune-control 1.0.6）

## 检查范围
- 插件：`packages/addons/script/dune-control/default.py`、`dune_menu_log.py`（AI PQ 入口 `menu_picture` → `_pick_apply("aipq", AIPQ_PRESETS, 30220)`），以及 AI PQ 引擎基准 `scripts/audit-aipq-probe.py`、`packages/addons/script/dune-features/scripts/aipq-engine.sh` 联动路径。
- Python 全家桶（`scripts/lint.sh` 同一口径）：
  - `py_compile`（15 个自研 py）
  - `pyflakes`
  - `flake8 --max-line-length=100`
  - `pylint --rcfile=scripts/pylintrc`（E/W 门禁）
  - `black --check --line-length 100`
  - `mypy --ignore-missing-imports`
- 另查：`msgfmt -c` 中英 `strings.po`、插件用到的所有 `L(数字)` 本地化 id 对照（zh_cn/en_gb 均无缺失、无未使用）；`audit-aipq-probe.py` 9 项 fixture。

## 发现与修复
1. **选择列表非当前项显示空括号 `[]`**（`_pick_apply` / `_pick_charset` / `_pick_ac3_transcode` 同一格式串）：
   - 旧格式：`"{} [{}] {}".format(label, "✓" if current else "", "(当前)" if current else "")` → 非当前项渲染成「低 [] 」，AI PQ 三档菜单、画质档位、字幕编码、AC3 开关全部受影响。
   - 新增 `_choice_label(label_id, is_current)`：当前项显示 `低 [✓] （当前）`，非当前项只显示 `低`，不再出现空 `[]`。
2. **AI PQ / 画质档位应用失败只有一句「失败」**：
   - `_pick_apply` 原逻辑失败（节点缺失、只读、权限不足）只弹红色通知，没有脚本输出，用户无法判断是节点不可写还是参数错误。
   - 现失败时保持红色通知，并调用 `_show(title_id, out)` 弹出脚本详细输出（与 PPPoE/设备注册失败处理一致）。
3. 版本同步：`script.dune-control` `1.0.5` → `1.0.6`（`addon.xml` 与 `package.mk` 对齐），中英 changelog 补 1.0.6 条目。

## 未发现问题的检查项
- Python 全家桶 6 项全 PASS（lint.sh 汇总 FAIL=0，aarch64 ASan 仅 SKIP 依赖缺失）。
- AI PQ 档位契约：`AIPQ_PRESETS` 仍为 low/middle/high（30211/30212/30213），不暴露 off/30210；底层 `aipq-engine.sh` off 还原能力不变。
- `aipq-engine.sh` 逻辑回归（fixture）：
  - `--preset` 缺参数 rc=2、未知档位 rc=1；
  - dry-run 不写 sysfs；
  - middle 重复 apply 数值幂等；off 还原 25 场景表/pq_base；
  - `audit-aipq-probe.py` 9/9 = 100%（含 full/partial/diag/empty/incomplete/无 aipq_en、middle→off、旧残留无 pq_base）。

## 新增回归
- `scripts/smoke-test-dune` 新增 §29g-6 R132 Python mock（不依赖真机/Kodi 运行环境）：
  - 模拟顶层菜单「视频→AI PQ→高」验证调用 `aipq --current`、`aipq --preset high --apply`；
  - 验证三档标签为 `L30211` / `L30212 [✓] L30005` / `L30213`，无空 `[]`；
  - 验证成功通知文案与 info 图标；
  - 模拟应用失败（写入策略失败）验证 error 通知 + textviewer 展示脚本输出；
  - 模拟取消不发 `--apply`；
  - 校验 `addon.xml` 与 `package.mk` 版本一致为 1.0.6。

## 复测结果
- [x] `bash scripts/lint.sh -v`：Python 6 项（py_compile/pyflakes/flake8/pylint/black/mypy）全 PASS，整体 FAIL=0
- [x] `python3 scripts/audit-aipq-probe.py`：9/9 = 100%（fixture）
- [x] `bash scripts/smoke-test-dune`：**PASS=233 FAIL=0 SKIP=104**（R132 新判据 PASS）
- [x] `bash scripts/ci-local.sh`：`FAIL=0 SKIP=1`（lint / aipq-bench / skin-audit / smoke / ant 全 PASS；仅 asan-aarch64 依赖缺失 SKIP）
- [x] `ant validate audit kdk`：BUILD SUCCESSFUL（kdk errors=0 warnings=0）
- [x] `msgfmt -c`：zh_cn / en_gb PO 零错误
- [ ] 真机验收：增量编译后 AI PQ 三档列表无 `[]`、应用失败可见原因、低/中/高实际画面效果仍需设备确认。
