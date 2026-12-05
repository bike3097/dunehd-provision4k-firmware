#!/usr/bin/env bash
# 独立编译 sc2_s905x4_tencent_aurora4pro.dts
# 四步: cpp 预处理 → Python 求值 cell 算术 → dtc 编译 → verify
# 依赖: bash + cpp (gcc) + python3 + dtc
set -euo pipefail

SOC_ROOT="${SOC_ROOT:-/workspace/coreelec/linux-amlogic}"
DTS_SRC="${SOC_ROOT}/arch/arm64/boot/dts/amlogic/sc2_s905x4_tencent_aurora4pro.dts"
DTS_DIR="${SOC_ROOT}/arch/arm64/boot/dts/amlogic"
OUT_DIR="${OUT_DIR:-/workspace/dtb_out}"
rm -rf "${OUT_DIR}" && mkdir -p "${OUT_DIR}"

echo "==> 1/4 cpp 预处理 (#include + dt-bindings 宏展开)"
cpp -E -P -nostdinc \
  -D GPIOX_21=85 \
  -I "${DTS_DIR}" \
  -I "${SOC_ROOT}/arch/arm64/boot/dts" \
  -I "${SOC_ROOT}/include" \
  -undef -x assembler-with-cpp -D__linux__ \
  "${DTS_SRC}" > "${OUT_DIR}/step1_cpp.dts"
echo "    $(wc -l < "${OUT_DIR}/step1_cpp.dts") 行"

echo
echo "==> 2/4 Python 求值 <...> 内的 C 算术表达式"
python3 /workspace/eval_cells.py \
  "${OUT_DIR}/step1_cpp.dts" \
  "${OUT_DIR}/step2_eval.dts"

echo
echo "==> 3/4 dtc 编译 DTB"
dtc -I dts -O dtb \
  -o "${OUT_DIR}/sc2_s905x4_tencent_aurora4pro.dtb" \
  -b 8 \
  "${OUT_DIR}/step2_eval.dts"
echo "    ✅ $(ls -lh "${OUT_DIR}/sc2_s905x4_tencent_aurora4pro.dtb" | awk '{print $5}')"

echo
echo "==> 4/4 verify关键属性"
dtc -I dtb -O dts \
  -o "${OUT_DIR}/aurora4pro_check.dts" \
  "${OUT_DIR}/sc2_s905x4_tencent_aurora4pro.dtb"

echo
echo "--- model / dt-id ---"
grep -E 'model|amlogic-dt-id|coreelec-dt-id' "${OUT_DIR}/aurora4pro_check.dts" | head -5

echo
echo "--- pcie@f5000000 (应 okay) ---"
awk '/pcie@f5000000/{p=1} p && /status|reset-gpio/{print; if(/status/) exit}' \
    "${OUT_DIR}/aurora4pro_check.dts"

echo
echo "--- ethmac@fdc00000 (应 rgmii + internal_phy=2) ---"
awk '/ethernet@fdc00000/{p=1} p && /internal_phy|phy-mode|phy-handle|status/{print; if(/status/) exit}' \
    "${OUT_DIR}/aurora4pro_check.dts"

echo
echo "--- sdio@fe088000 (sd_emmc_a, 应 disabled) ---"
awk '/sdio@fe088000/{p=1} p && /status/{print; exit}' "${OUT_DIR}/aurora4pro_check.dts"

echo
echo "--- sd@fe08a000 (sd_emmc_b, 应 disabled) ---"
awk '/sd@fe08a000/{p=1} p && /status/{print; exit}' "${OUT_DIR}/aurora4pro_check.dts"

echo
echo "--- ext_mdio PHY reset gpio ---"
awk '/mdio@0/{p=1} p && /reset-gpios/{print; exit}' "${OUT_DIR}/aurora4pro_check.dts"

echo
echo "======== 产物 ========"
ls -lh "${OUT_DIR}/"*.dtb "${OUT_DIR}/"*_check.dts
echo
echo "✅ 独立编译成功, 无需 CoreELEC 完整构建"
