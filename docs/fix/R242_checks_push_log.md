# R242 门禁、复测与推送记录

日期：2026-12-25
分支：`coreelec-21-cpm` → `origin`（`dunehd-provision4k-firmware`）
基线：`bf487afead`（R241）
目标版本：`1.0.1R1beta93`、`skin.bluray 2.0.0~rc171`、`script.dune-control 1.0.16`

## 1. 第一轮复测

- `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`，exit 0。
  - Python：py_compile 48 个、pyflakes、flake8、pylint、black、mypy 全 PASS；
  - Shell：bash -n / dash -n / shellcheck PASS；
  - C：cppcheck、clang-tidy、ASan+UBSan 8 组 PASS；aarch64 交叉 ASan 因 `aarch64-linux-gnu-gcc/qemu-aarch64` 缺失按既有记录 SKIP；
  - Skin：kdk 3.4.0 Kodi Omega 检查 `errors=0 warnings=0 muted=0`，结论 PASS。
- `bash scripts/smoke-test-dune`：`PASS=352 FAIL=0 SKIP=113`，exit 0；R242 块通过（含 `tools/dune-control-r242/test_emby_switch.py`）。
- 皮肤专项：
  - `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray`：全部 PASS（xml 81 / info 129 / var 94 / include 577 / texture 485 / po 263 / focus 203 / version 1，失败 0）；
  - `python3 scripts/verify-skin-clean.py --root packages/mediacenter/kodi-theme-bluray`：PASS（news ≤1500 字符、无死项、版本一致）；
  - `python3 scripts/skin_button_contract.py`：PASS（78 checks）。
- 补丁与 C++ 离线校验：
  - 在干净 `/home/user/audit-kodi/emby-r168-base` 副本上按 `102 → 105 → 117 → 119` 顺序 `patch -p1 --fuzz=0 --batch` 全部 rc=0（4/4，无 .rej）；
  - `g++ -std=c++17 -DTARGET_POSIX -DTARGET_LINUX -fsyntax-only` 分别编译 `EmbyService.cpp` 与 `MediaSettings.cpp`，均 rc=0；
  - 补丁内 `system/settings/settings.xml` ElementTree 解析 PASS；
  - 皮肤/插件 81 个 XML 文件 ElementTree 解析 PASS；dune-control 与皮肤 4 个 `strings.po` `msgfmt -c` rc=0；
  - `python3 tools/dune-control-r242/test_emby_switch.py` PASS；`python3 tools/dune-control-r207/test_p1.py` 15/15 PASS。

## 2. 第二轮复测

> 第二轮在最终文档/注释修订后重跑，结果与第一轮一致，详见仓库最新提交前的终端记录；记录口径：`lint.sh -v` FAIL=0 SKIP=1、`smoke-test-dune` PASS=352 FAIL=0 SKIP=113。

## 3. 已知限制 / 未验证项

- 本机无完整交叉构建树与 FFmpeg 开发头文件：无法离线编译完整 `kodi.bin`，`GUIWindowVideoBase.cpp` 仅做补丁应用/人工复核；需 WB 构建机按 `docs/wb-followup-R242.md` 重编并真机验收。
- 真机尚未验证 Emby 开关切换后的 UI、库清理/重建、剧库目录点击、海报比例及回写 timer 跳过行为。
- aarch64 交叉 ASan 因工具链缺失记 SKIP，不计为通过项。

## 4. 推送记录

- 提交内容：Kodi 补丁 102/119、dune-control 1.0.16、皮肤 2.0.0~rc171、verify/smoke 门禁、R242 文档与 beta93/README 版本同步。
- 推送目标：`git push origin coreelec-21-cpm`；提交哈希与推送结果见最终执行输出（推送后仓库 `HEAD` 即最新 R242 提交）。