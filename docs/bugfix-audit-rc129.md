# 自研代码审计 / Bug 修复报告（rc129 / beta53）

- 分支 `coreelec-21-cpm`，基线 `59e9812794`
- 范围：`scripts/lint-scope.txt` 内 58 个自研文件（13 py + 44 sh + 1 c）逐文件人工审计
- 结论：发现并修复 15 类真实功能缺陷，全部通过 lint / ant / 冒烟复测

## 审计发现与修复清单

- [x] **cn-defaults-heal.py `_rewrite_tag()` 自闭合标签失效**：`<setting id="X" default="true" />` 不含 `value=` 也不含 `</setting>`，原逻辑原样返回，R64/R72 迁移静默不生效。补自闭合分支插入 `value="..."`（实测自闭合/default=true/属性式/文本式 5 种形态全部正确）。
- [x] **webserver-selfheal.py 自闭合无 value 节点重复插入**：缺 `value` 属性的 `<setting id="X" />` 既不被情形1/2匹配，又被判为 missing 追加重复节点；新增情形2b 原地补 `value="..."`（模拟 guisettings 验证无重复节点）。
- [x] **skin-selfheal.sh 空值/自闭合皮肤值修不掉 + 偏离注释**：
  - `-z "$cur"` 分支只处理成对标签，`value=""` 与自闭合 `<setting id="lookandfeel.skin" />` 不会修复（webserver-selfheal 的 DESIRED 并不含 lookandfeel.skin）；补齐属性式/自闭合分支。
  - 注释声明"目标皮肤缺失则不做降级"，实现未校验；补 `[ -d "$ADDONS_DIR/$TARGET_SKIN" ]` 守卫，避免把配置指向不存在的皮肤。
- [x] **device-fingerprint.sh `get_soc_serial()` 多行脏值**：`/proc/cpuinfo` 塞进 `first_existing` 先输出 `processor : 0`，随后又 echo Serial，JSON 里 soc_serial 变成多行串。改为仅查 secure-monitor 节点，取不到再 awk cpuinfo Serial（mock SYSROOT 实测只输出 `deadbeef`）。
- [x] **device-fingerprint.sh `get_efuse_mac()` fallback 路径失效**：用 `first_existing` 返回值判空后固定读第一条路径，第二条 `/sys/devices/platform/efuse/efuse0/nvmem` 永远读不到；改为逐候选 `-r` 检查后用 `od` 读取。顺手移除 `get_bt_mac` 中无意义的 `[ -d "$h/address" ] && continue`。
- [x] **hdmi-watchdog.sh `capture_baseline()` 可能死循环**：`i` 只在 CTS>0 时递增，CTS 长期读不到会永久阻塞；增加最大尝试次数上限（样本数×10），样本不足返回失败交由上层重试。
- [x] **hdmi-recover.sh `read_kodi_setting()` 不认属性式 guisettings**：原 sed 只匹配 `<setting>值</setting>`，而本仓库 guisettings 全为 `<setting id="X" value="Y" />`，导致端口/认证读取为空、curl 落回无认证 8080；改用 awk 同时支持属性式、文本式和跨行文本式（单测 4 种键全部正确）。
- [x] **wifi-selfheal.sh forced-up 基线采集时机错误**：`DMARK=$(dmesg|wc -l)` 放在 `ip link set up` 之后，本次 forced up 新增的 Firmware up/Register interface 行被算进基线，后续判断永远看不到新日志；将基线采集前移到 `ip link set up` 之前。
- [x] **boot-trace.sh 崩溃路径 DISAPPEARED 判断恒真**：`prev_crash=$crashes` 写在 DISAPPEARED 判断之前，`crashes -le prev_crash` 永远成立，崩溃时重复记录 DISAPPEARED；将赋值移到判断之后。
- [x] **audio-hotplug.py 部分失败也更新幂等基线**：`ok>0` 即写 LAST_CAP，部分 RPC 失败项下次事件不会再重试；改为 `ok > 0 and fail == 0` 才写基线，注释同步更新。
- [x] **dv5-patch-dovi.py 两处**：
  - `patch_modinfo_kv()` slow path 先 note+append 后落入公共 note+append，重复日志；改为 if/else 各记一次。
  - `.strtab` 重命名前用原始快照校验旧符号字节，防止误改非预期内容（兼容共享后缀串场景）。
- [x] **dovi5-apply `read_conf()` 行内注释混入配置值**：`ENABLE=yes # comment` 会把注释带进值；sed 增加剥离 `#` 后内容。
- [x] **dovi5-prepare stamp 快路径缺 ST_OUT 校验**：损坏/只有两字段的 stamp 可让空 sha 与空 `sha OUTPUT` 相等而发布未校验文件；增加 `[ -n "$ST_OUT" ]` 条件。
- [x] **strm-probe.py 超限重定向当成成功**：重定向超过 MAX_HOPS 后循环自然结束 `resp=None`，main 因 `err=None` 返回 0；改为返回明确错误字符串并在判读段打印，退出码 1（本地 302 环路实测通过）。
- [x] **参数解析健壮性**：
  - `dune-rollback.sh` 未知参数既在 case 内 `shift` 又在循环尾 `shift`，会吞掉下一个有效选项（如 `--bogus --dovi5-off --confirm` 被跳过）；移除 case 内 shift。
  - `aipq-engine.sh / vxp-engine.sh / dv-tune.sh / vs10-engine.sh / check-logging-convention.sh / verify-addon-filteredmovies` 的 `shift 2` 缺参数守卫，提供单参数（如 `--preset`）时可能死循环；补 `[ $# -ge 2 ]` 检查并报错退出。
- [x] **aipq-engine.sh 重复 apply 二次缩放**：以当前 `pq_default` 为基准，每次 `--apply` 都在上次缩放结果上再乘系数；新增持久化 `pq_base` 保存首次应用前原始基准，重复 apply 数值稳定（mock 实测两次 middle 均为 `0 0 38 15 15 0 0 0 0 0`）。

## 复测结果（最终工作树）

- [x] `bash scripts/lint.sh`：`FAIL=0 SKIP=0`（py_compile/pyflakes/flake8/pylint/black/mypy/bash -n/dash -n/shellcheck/cppcheck/clang-tidy/ASan/UBSan/kdk 全过）
- [x] `ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint`：BUILD SUCCESSFUL（ant lint 内 `LINT_NO_KDK=1` 跳过重复 kdk 属既有设计，独立 kdk 已全过）
- [x] `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py`：8 项全 PASS
- [x] `bash scripts/verify-kdk`：errors=0 warnings=0 muted=517
- [x] `bash scripts/smoke-test-dune`：`PASS=162 FAIL=0 SKIP=104`（与基线一致；104 条镜像级判据因云主机无镜像产物恒 SKIP）
- [x] 针对性回归脚本：cn-defaults `_rewrite_tag` 5 形态、webserver-selfheal 自闭合、device-fingerprint mock SYSROOT、hdmi-recover 4 键读取、dune-rollback 未知参数、aipq 重复 apply、strm-probe 302 环路（退出码 1）均符合预期

## 遗留/说明

- 未改版本号（rc129 / beta53 不变）。
- `dune-loader` 等其余已审计文件未发现需修复的功能缺陷；未改动上游/第三方代码。