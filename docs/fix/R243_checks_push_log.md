# R243 门禁、复测与推送记录

日期：2026-12-25
分支：`coreelec-21-cpm` → `origin`（`dunehd-provision4k-firmware`）
基线：`59cf5bdcbd`（R242）
目标版本：`1.0.1R1beta93`（皮肤 `2.0.0~rc171`、`script.dune-control 1.0.16` 不变）、Kodi 内置补丁 24 个（新增补丁 123）

## 1. 第一轮复测

- `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`，exit 0。
  - Python：py_compile 49 个（R243 测试已登记 `scripts/lint-scope.txt`）、pyflakes、flake8、pylint、black（100 列）、mypy 全 PASS；
  - Shell：bash -n / dash -n / shellcheck PASS；
  - C：cppcheck、clang-tidy、ASan+UBSan 8 组 PASS；aarch64 交叉 ASan 因 `aarch64-linux-gnu-gcc/qemu-aarch64` 缺失按既有记录 SKIP；
  - Skin：kdk 3.4.0 Kodi Omega `errors=0 warnings=0 muted=0`，PASS。
- `bash scripts/smoke-test-dune`：`PASS=353 FAIL=0 SKIP=113`，exit 0；R243 块通过。
- `python3 tools/kodi-r243/test_volume_curve.py`：PASS，输出
  `volume curve: 0%=-60.000dB 25%=-24.082dB 50%=-12.041dB (gain 0.250, old 0.032) 100%=0.000dB`。
- 皮肤专项：`skin_audit.py` 全部通过；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS（78 checks）。
- 补丁校验：`kodi-123-r243-volume-curve.patch` 在干净 `emby-r168-base`（`AEUtil.h` 与 `kodi-dune` 基线 SHA256 一致）`patch -p1 --fuzz=0 --batch --dry-run` 通过，rc=0；补丁统计 1 文件 +17/-9 行；`compile_check_all.sh` 已含 `P_R243`（24 补丁，顺序 `P_R238 < P_R243 < P_CMV40`）。
- `bash -n tools/emby-r146/compile_check_all.sh`：exit 0。

## 2. 第二轮复测

- `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`，exit 0（Python 49 个、Shell、C、kdk 全 PASS；交叉 ASan 工具缺失按既有记录 SKIP）。
- `bash scripts/smoke-test-dune`：`PASS=353 FAIL=0 SKIP=113`，exit 0。
- 皮肤三项专项复跑全部 PASS；补丁 123 dry-run 零 fuzz 应用通过。

## 3. 已知限制 / 未验证项

- 本机无完整 Kodi 交叉构建树与权威基线 tar：`compile_check_all.sh` 按既有口径 SKIP，未编译完整 `kodi.bin`；补丁 123 仅修改头文件 `AEUtil.h`，通过抽取补丁函数生成 g++ C++ harness 运行验证 + 补丁零 fuzz 应用 + `compile_check_all.sh` 序列检查。
- 真机未验收：需 WB 重编 `kodi.bin`（101.50→…→122→123→dovi-cmv40）后按 `docs/wb-followup-R243.md` 在电视音量 33 下验证 25/50/75/100% 听感与 OSD 百分比、直通/多声道播放回归。
- 若真机 50% 仍偏轻或偏响，可按用户听感微调公式系数（当前平方律 `40*log10(level)`），本轮不引入可调设置项。

## 4. 推送记录

- 提交内容：补丁 123 音量曲线、compile_check_all/lint-scope/smoke-test 门禁、R243 测试与文档、beta93 发布说明/README。
- 推送目标：`git push origin coreelec-21-cpm`；提交哈希与推送结果见最终执行输出（推送后仓库 `HEAD` 即最新 R243 提交）。