# AI PQ 插件功能完善记录（rc129 / beta53）

## 本轮改动

- [x] **重复注册提示**：`default.py` 注册前先查 `device-guard.sh --enrolled`；已注册不再弹确认框/不重复写 allowlist，直接通知 `#30305`「设备已注册，无需重复注册」；注册成功后再次点击注册即走该分支（mock 实测：首次注册提示「设备已注册」，二次点击提示「设备已注册，无需重复注册」且无 yesno）。
- [x] **注册异常回显**：注册失败时除红色通知外，弹出脚本详细输出；并发窗口下 `--enroll` 返回"无需重复注册"时也按已注册提示处理，不再误报注册成功。
- [x] **补全清除设备注册**：插件暴露 `device-guard.sh --reset`，系统菜单新增第 4 项「清除设备注册」，二次确认后清空 allowlist/绑定状态并通知「设备注册已清除」；清除后可重新注册（带确认框）。
- [x] **设备绑定状态实时刷新**：打开「设备绑定状态」先执行 `--check` 刷新指纹/机型软门禁状态，再展示 `--status`，避免显示上次开机旧状态。
- [x] **探测输出清理**：`aipq-engine.sh` / `vxp-engine.sh --probe` 去掉末尾裸数字（原直接 `echo "$found"`），改为仅日志汇总并显式 `return 0`，插件文本查看器输出更整洁。
- [x] **设备指纹有效性对齐**：`device-guard.sh` 的 `is_enrolled` / `do_enroll` 同时拒绝 `unavailable` 哨兵（与 `device-fingerprint.sh` 的 `bindable` 判定一致），避免无 sha256 工具时误注册。
- [x] **补齐英文串**：en_gb 新增 `#30305`（原仅 zh_cn 有）及 `#30306-#30308`（清除注册三串），双语对齐。

## 复查测试

- [x] `bash scripts/lint.sh`：`FAIL=0 SKIP=0`
- [x] `ant validate audit kdk lint`：BUILD SUCCESSFUL（kdk errors=0 warnings=0）
- [x] `skin_audit.py`：8 项 PASS
- [x] `verify-kdk`：errors=0 warnings=0
- [x] `smoke-test-dune`：`PASS=162 FAIL=0 SKIP=104`
- [x] mock 全流程：首次注册成功→二次注册提示"设备已注册，无需重复注册"→状态刷新显示 OK/ENROLLED=yes→清除注册→可重新注册；设备指纹探测正常。
