# R244 门禁、复测与推送记录

日期：2026-12-25
分支：`coreelec-21-cpm` → `origin`（`dunehd-provision4k-firmware`）
基线：`99bb8cccab`（R243）
目标版本：`1.0.1R1beta93`（皮肤 `2.0.0~rc171`、`script.dune-control 1.0.16`、`dune-features 1.0.11`、`dune-selftest v6.3` 不变）、Kodi 内置补丁 24 个（修订补丁 102）

## 1. 第一轮复测

- `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`，exit 0。
  - Python：py_compile 51 个（含 R242/R243/R244 测试）、pyflakes、flake8、pylint、black（100 列）、mypy 全 PASS；
  - Shell：bash -n / dash -n / shellcheck PASS；
  - C：cppcheck、clang-tidy、ASan+UBSan 8 组 PASS；aarch64 交叉 ASan 因工具链缺失按既有记录 SKIP；
  - Skin：kdk 3.4.0 `errors=0 warnings=0 muted=0`，PASS。
- `bash scripts/smoke-test-dune`：`PASS=354 FAIL=0 SKIP=113`，exit 0；R244 块通过。
- `python3 tools/dune-r244/test_audit_today.py`：PASS（补丁 102 取消回调/回调注册/无 GUI join、7 槽×10 项可见真值表、影片/剧集条件穷举、孤儿 SQL 保护多版本、恢复服务脚本与换行、R243 曲线脚本）。
- `python3 tools/dune-control-r242/test_emby_switch.py`、`python3 tools/kodi-r243/test_volume_curve.py`、`python3 tools/dune-control-r207/test_p1.py`：全 PASS。
- 皮肤专项：`skin_audit.py` 全部通过、`verify-skin-clean.py` PASS、`skin_button_contract.py` PASS（78 checks）。
- 补丁与 C++：干净 `emby-r168-base` 上 `102→105→117→119→123` 顺序零 fuzz 应用 5/5 通过；`EmbyClient.cpp`/`EmbyService.cpp`/`MediaSettings.cpp` g++ `-std=c++17 -DTARGET_POSIX -DTARGET_LINUX -fsyntax-only` 全 rc=0。
- `bash scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz`：PASS（0001→0009 补丁栈与全部单测）。

## 2. 第二轮复测

- `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`，exit 0（Python 51、Shell、C、kdk 全 PASS；交叉 ASan 工具缺失按既有记录 SKIP）。
- `bash scripts/smoke-test-dune`：`PASS=354 FAIL=0 SKIP=113`，exit 0。
- 皮肤三项专项：全部 PASS；`verify-addon-filteredmovies --tarball` PASS（exit 0）。

## 3. 已知限制 / 未验证项

- 本机无完整 Kodi 交叉构建树与 FFmpeg 开发头文件：未编译完整 `kodi.bin`；`GUIWindowVideoBase.cpp` 仅补丁应用 + 人工复核；补丁 102 关键 cpp 已语法编译。需 WB 按 `docs/wb-followup-R244.md` 真实构建并取得 `compile_check_all.sh` PASS（不能以 SKIP 当通过）。
- beta93 尚未 WB 构建、未真机验证；全部真机验收项见 `docs/wb-followup-R244.md`。
- 剧库插件为独立安装包，不随固件构建；最终包 SHA256 `99c05ba77c3a2650c204687c586f4d185535644125297ea724b87e24b8b35a2b`。

## 4. 推送记录

- 提交内容：R244 审计修复（补丁 102 Emby WebSocket curl 取消回调、恢复服务末尾换行、R242 测试 lint 清理、R244 回归测试与 lint-scope 登记）、R244 审计/WB 交接/检查日志文档、README 与 beta93 发布说明同步。
- 推送目标：`git push origin coreelec-21-cpm`；提交哈希与推送结果见最终执行输出（推送后仓库 `HEAD` 即最新 R244 提交）。