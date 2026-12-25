# R245：R238–R244 审计后续三项修复（并入未构建 beta93）

日期：2026-12-25
基线：分支 `coreelec-21-cpm`，HEAD `f8a33a887e`（R244）
版本口径：固件仍为 `1.0.1R1beta93`（`DUNE_RELEASE_TAG` 未改动、未新开 beta94），Kodi 内置补丁仍为 24 个（修订补丁 102/123，并修正补丁 122 一处既有 hunk 偏移头），`lint-scope.txt` 未新增文件（Python 门禁仍 51 个）。

## 一、现象与影响

1. **补丁 102 curl `XFERINFODATA` 悬垂地址（潜伏 UAF）**
   - `CEmbyWebSocket::Connect` 把 `CURLOPT_XFERINFOFUNCTION` 设为 `EmbyCancelTransfer`、`CURLOPT_XFERINFODATA` 设为 `&cancelled`。调用方 `CEmbyService::WatchEvents` 传入的是 lambda，隐式构造的临时 `std::function<bool()>` 仅存活到 `Connect()` 调用结束；`Connect()` 返回后 `m_handle` 继续持有该临时对象的地址。一旦后续在 `m_handle` 上触发 libcurl 进度回调，将解引用已析构的 `std::function`。
2. **`emby_writeback.py` 关闭 Emby 后在途推送不复查开关**
   - `emby_disabled` marker 原先只在 `sync_once()` 开头查一次。若同步过程中用户关闭 Emby，`_apply_pending` 仍会继续逐项调用 `api.apply(action)`（每项最长等待超时），直到整轮 pending 跑完。
3. **补丁 123 音量曲线非有限值兜底不对称**
   - `std::clamp(NaN, ...)` 不收敛 NaN：`PercentToGain(NaN)` 因 `std::max(-60.0f, NaN)` 返回 `-60.0f`，而 `GainToPercent(NaN)` 最终 `std::pow(10, NaN)` 返回 `NaN`；`Inf` 输入也未显式处理，违反 API 返回有限合法值的契约。
4. **（门禁阻断附带项）补丁 122 既有 hunk 偏移产生 `.orig` 导致编译门禁误中止**
   - 补丁 122 的 `CurlBuffer.cpp` 第 7 段头写 `@@ -3707,7 +3732,9 @@`，实际匹配在第 3708 行（offset 1 line）。GNU patch 对非零偏移 hunk 会写 `.orig` 备份，`compile_check_all.sh` 的 `.rej/.orig` 检查因此 FAIL，根本进不到交叉编译步骤（HEAD 原样复现，与本次 102/123 修改无关）。

## 二、已确认事实与根因证据

1. **curl handle 生命周期边界**（解包干净 `sources/kodi/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1.tar.gz` 至 `/tmp` 并按 `compile_check_all.sh` 顺序打完 24 补丁取证）：
   - 文件：`xbmc/filesystem/Emby/EmbyClient.cpp`（仅补丁 102 修改它，且是新文件单 hunk `@@ -0,0 +1,1511 @@`）。
   - `Connect` 内唯一一次 `curl_easy_perform(handle)` 使用 `CURLOPT_CONNECT_ONLY = 1L`（只做 TCP/TLS 连接）；连接成功后该 handle 赋给 `m_handle`，后续所有 `curl_easy_*` 调用仅有：`curl_easy_getinfo(CURLINFO_ACTIVESOCKET)`（`Connect` 内）、`curl_easy_send`（`SendAll`）、`curl_easy_recv`（`ReadHandshake`/`ReadMessage`）、`curl_easy_cleanup`（`Close` 与各失败分支），**之后再无 `curl_easy_perform` 或 `curl_multi_*` 调用**。失败分支均立即 `curl_easy_cleanup(handle)`，handle 不会泄漏到 `Connect` 之外。
   - 因此采用最小修复方案 (b)：取消回调只在阻塞 `connect` 的 `curl_easy_perform` 阶段需要，成功返回后立即摘除回调与数据指针即可，无需改 `CEmbyWebSocket` 类布局或成员初始化顺序。
2. **回写开关与队列语义**：
   - 开关函数实际名为 `is_emby_enabled(marker_path=None)`（环境变量 `DUNE_EMBY_ENABLED` 优先，其次检查 marker 文件）。`dune-emby-writeback.service` 的 `ConditionPathExists=!/storage/.kodi/userdata/emby_disabled` 只在 systemd 启动任务时判断一次，运行中关闭必须靠进程内复查。
   - 原 `sync_once` 开头 disabled 分支不改写状态文件并返回 `"status": "disabled"`；正常完成分支保存 `last_run`/`last_result`/`pending_count` 等字段。修复保持两种格式不变。
3. **音量曲线根因**：
   - `AEUtil.h` 已含 `<cmath>`（补丁 123 第一个 hunk 引入），`std::isfinite` 可用（交叉工具链 `aarch64-libreelec-linux-gnueabihf-g++` 编译实测通过）。
   - 非有限输入约定：`PercentToGain` 对 NaN/+Inf/-Inf 统一返回 `-60.0f`；`GainToPercent` 对 NaN/-Inf 返回 `0.0f`、+Inf 返回 `1.0f`，二者均收敛到合法闭区间，且与 `PercentToGain` 的 `-60dB ↔ 0%`、`0dB ↔ 100%` 端点互逆一致。

## 三、最小修复内容（含文件与函数）

1. `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`
   - 文件段：`xbmc/filesystem/Emby/EmbyClient.cpp`（完整替换该新文件段落，其余文件段未动），函数 `CEmbyWebSocket::Connect`：在 `curl_easy_perform` 成功（非 `CURLE_OK` 失败分支已 cleanup 返回）之后立即追加：
     ```cpp
     curl_easy_setopt(handle, CURLOPT_XFERINFOFUNCTION, NULL);
     curl_easy_setopt(handle, CURLOPT_XFERINFODATA, NULL);
     ```
   - 保留 `Connect` 内原有的 `EmbyCancelTransfer` 与 `&cancelled` 设置，因此 `test_audit_today.py` 原有取消回调断言无需放松。
2. `packages/addons/script/dune-control/emby_writeback.py`
   - `_apply_pending(state, api, now, marker_path=None)`（新增可选参数，兼容 `test_p1.py` 的三参调用）：每次 `api.apply(action)` 前复查 `is_emby_enabled(marker_path)`；发现关闭则置 `disabled = True` 并 `break`，返回字典新增 `"disabled"` 键。剩余 pending 项不删除、不递增 `attempts`、不改 `next_retry`；本轮已成功推送的项照常从 pending 移除并更新 baseline。
   - `sync_once`：调用 `_apply_pending` 前再复查一次开关（此时若关闭直接按 `"status": "disabled"` 返回，不改状态文件）；`_apply_pending` 返回 `disabled`（或结束后发现开关已关闭）时保存 `state`（`last_result="disabled"`，保留剩余队列与已推送结果），返回 `status="disabled"`、`ok=True`，字段与现有返回格式一致。
3. `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-123-r243-volume-curve.patch`
   - 在 `/tmp` 基线修改 `AEUtil.h` 后用 `diff -u`（`a/... b/...` 前缀、3 行上下文、与原补丁一致的 `---/+++` 头）重生成补丁：
     - `PercentToGain`：首行改为 `if (!std::isfinite(value) || value <= 0.0f) return -60.0f;`（后续 `std::clamp` 与 `40.0f * std::log10(level)` 不变）。
     - `GainToPercent`：首行改为 `if (!std::isfinite(gain)) return gain > 0.0f ? 1.0f : 0.0f;`（NaN 比较为 false 落 0%，+Inf 落 100%，-Inf 落 0%）。
4. `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-122-r238-dt-dl-dts-pairing.patch`
   - 仅将 `CurlBuffer.cpp` 第 7 段头 `@@ -3707,7 +3732,9 @@` 改为 `@@ -3708,7 +3732,9 @@`（不改任何 `+`/`-`/上下文行）。实测全序列应用时 24 个补丁全部 0 offset / 0 fuzz，产物 `CurlBuffer.cpp` 与修复前逐字节一致（`cmp` 通过），不再生成 `.orig`。
5. 回归测试（全部加在既有已登记文件中，`scripts/lint-scope.txt` 与计数断言未动）：
   - `tools/dune-control-r242/test_emby_switch.py`：新增 `test_writeback_disable_mid_sync()`，覆盖 ①`_apply_pending` 首条推送后写入 marker，断言只发 1 次推送、剩余 3 条队列原样保留且重试计数不变；②`sync_once` 循环内关闭后返回 `status="disabled"`、保存的 `pending_count` 与剩余队列正确；③`sync_once` 初始检查之后、推送前出现 marker 时 0 次推送且磁盘队列不变。
   - `tools/kodi-r243/test_volume_curve.py`：C++ harness 补 NaN/+Inf/-Inf 三输入下两个函数的精确返回值断言、`NaN` 往返有限且为 0% 断言，以及补丁含 `!std::isfinite(...)` 静态断言；0/25/50/100%、单调性、平方律增益与逆运算原有断言全部保留。
   - `tools/dune-r244/test_audit_today.py`：保留全部原有断言，新增 R245 顺序断言（`curl_easy_perform` 之后、`m_handle = handle` 之前必须清零 `XFERINFOFUNCTION` 与 `XFERINFODATA`）。
6. 文档：`docs/fix/R245_audit_fix.md`（本文件），`release-notes-1.0.1R1beta93` 与 `README.md` 追加 R245 并入 beta93 记录。

## 四、复测命令与实测结果

1. `python3 -B tools/kodi-r243/test_volume_curve.py`：exit 0，`volume curve: 0%=-60.000dB 25%=-24.082dB 50%=-12.041dB (gain 0.250, old 0.032) 100%=0.000dB`，`R243 volume curve assertions OK`。
2. `python3 -B tools/dune-control-r242/test_emby_switch.py`：exit 0，`R242 Emby switch / writeback marker / Juku slot assertions OK`。
3. `python3 -B tools/dune-control-r207/test_p1.py`：exit 0，`Ran 15 tests ... OK`（15/15 PASS）。
4. `python3 -B tools/dune-r244/test_audit_today.py`：exit 0，`R244 audit assertions OK`。
5. `bash scripts/lint.sh -v`：exit 0，汇总 `FAIL=0 SKIP=0`（Python 51 文件 py_compile/pyflakes/flake8/pylint/black/mypy 全 PASS，Shell、C 含 aarch64 cross ASan/UBSan、皮肤 kdk 全 PASS）。
6. `bash scripts/smoke-test-dune`（shebang `#!/bin/sh`，按既有惯例以 bash 运行）：exit 0，`PASS=472 FAIL=0 SKIP=29`（SKIP 均为无完整镜像/target 产物等既有离线跳过项）。
7. `bash tools/emby-r146/compile_check_all.sh`：exit 0，非 SKIP。24 补丁零 fuzz 应用后，用真实 `compile_commands.json`（1542 条）交叉 flags 编译 45 个 cpp 单元全部 OK（含 `EmbyClient.cpp`），0 失败。
8. `bash scripts/verify-kdk`：exit 0，`kdk 3.4.0` 报 `errors=0 warnings=0 muted=0`。
9. 皮肤三项：
   - `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray`：exit 0，`结论: 全部通过`（失败 0）。
   - `python3 scripts/verify-skin-clean.py`：exit 0，`皮肤清理门禁 PASS`。
   - `python3 scripts/skin_button_contract.py`：exit 0，`SKIN BUTTON CONTRACT: PASS (78 checks)`。
10. 补丁独立双重验证：在两份全新解压的干净 kodi tar 树上，按 `compile_check_all.sh` 顺序分别执行 `patch -p1 --dry-run --fuzz=0 --batch`（随后实应用）与 `git apply --check -p1`（随后 `git apply`），均为 **24/24 通过、0 offset、0 `.orig`/`.rej`**；应用后源码树中确认补丁 102 清零回调代码与补丁 123 `std::isfinite` 代码已生效。
11. `DUNE_RELEASE_TAG` 保持 `1.0.1R1beta93` 未修改；未执行 `git commit`/`push`/`checkout --`，未运行 `scripts/image`/`scripts/build`，未触碰 `build.DuneHD-Amlogic-ng.arm-21/` 与 `sources/` 缓存（交叉编译仅在 `/tmp` 写目标文件）。

## 五、风险与回滚

- **风险**：
  - 补丁 102 采用「连接后摘除进度回调」后，`m_handle` 在 CONNECT_ONLY 阶段之后不再响应 `EmbyCancelTransfer`。已核实后续只做非阻塞语义的 `curl_easy_send`/`curl_easy_recv`（代码自行循环 `WaitSocket` 100ms 并检查 `cancelled()` 回调参数，该参数为各函数自身形参，在其调用栈内始终存活），不依赖 curl progress 回调取消，关闭响应性不受影响。
  - `emby_writeback.py` 中途关闭时最多已有一条在途 HTTP 请求完成（无法中断已发出的单条请求），但下一条推送前立即中止；已推送项与未推送项在 pending/baseline 中保持一致，下次开启 Emby 后可继续回写剩余队列。
  - `PercentToGain(+Inf)` 按审计约定收敛到 `-60dB` 而非 0dB，极端异常输入下偏向静音，无爆音风险；正常 `[0,1]` 有限输入曲线完全不变。
- **回滚**：所有改动均未提交，回滚单文件可用 `git diff` 核对后反向应用对应 diff（或手工移除 `Connect` 内新增的 3 行 setopt/注释、恢复 `_apply_pending` 签名与 `sync_once` 分支、去掉 `std::isfinite` 两行判断及补丁 122 的 `-3708` 改回 `-3707`）。回滚补丁 102/123 不需要改 `compile_check_all.sh`（文件名与顺序未变）；回滚 `emby_writeback.py` 时需同步去掉新加的 Python 断言。

## 六、未覆盖（需真机验证项）

- 未构建完整 `kodi.bin` 与固件镜像，需 WB 构建未发布的 `1.0.1R1beta93`（重编 Kodi 使补丁 102/123 与补丁 122 生效）并刷机验证。
- 真机验收建议：
  1. Emby 事件监听连接中关闭总开关并立即重开（含服务器 IP 不可达导致卡在 8s connect 的场景）：确认 GUI 不卡死、无崩溃/UAF 报告，重开能正常建立 WebSocket 并收到事件。
  2. 堆积多条未回写的播放进度/收藏项，手动触发「立即同步」后在推送中途关闭 Emby 总开关：确认后续远端 Emby 条目不再收到 `UserData`/`PlayedItems`/`FavoriteItems` 写请求，`/storage/.config/dune-settings/emby_writeback.json` 中剩余 `pending` 与 `pending_count` 保留且 `last_result` 为 `disabled`；重新开启 Emby 后剩余队列能继续推送成功。
  3. 音量键 0/25/50/100% 听感与 OSD 显示正常、0% 静音，确认平方律曲线在 `AEUtil.h` 内联点无回归。
