# R251 两轮门禁与推送记录

日期：2026-12-26
分支：`coreelec-21-cpm`；基线 HEAD：`985cfbdd59`（beta97 发布回执）
版本：`1.0.1R1beta98`（源码修改，未 WB 构建）

## 一、代码冻结后的两轮本地门禁

| 门禁 | 第 1 轮 | 第 2 轮 |
|---|---|---|
| `bash scripts/lint.sh -v` | rc=0，FAIL=0 SKIP=1（本机无 aarch64 交叉 ASan 工具链，既有 SKIP） | rc=0，FAIL=0 SKIP=1 |
| `bash scripts/smoke-test-dune` | rc=0，PASS=357 FAIL=0 SKIP=113（无镜像产物，既有 113 条 SKIP） | rc=0，PASS=357 FAIL=0 SKIP=113 |
| `bash scripts/verify-kdk --strict` | rc=0，errors=0 warnings=0 muted=0，结论 PASS | rc=0，errors=0 warnings=0 muted=0，结论 PASS |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | rc=0，结论：全部通过 | rc=0，结论：全部通过 |
| `python3 scripts/verify-skin-clean.py` | rc=0，皮肤清理门禁 PASS | rc=0，皮肤清理门禁 PASS |
| `python3 scripts/skin_button_contract.py` | rc=0，PASS (78 checks) | rc=0，PASS (78 checks) |
| `python3 -B scripts/check-r219-dtb.py --selftest` | rc=0，R219 DTB 门禁自检 OK（dtc 1.4.5 / 1.7.0） | rc=0，R219 DTB 门禁自检 OK |
| `bash tools/emby-r146/compile_check_all.sh` | rc=3 SKIP（本机缺 `sources/kodi/kodi-e0614*.tar.gz` 与含 compile_commands.json 的构建目录；语法与 28 补丁登记由 smoke R251 校验） | 同左（单次执行） |

对比基线（R250 后）：smoke 为 PASS=356 FAIL=0 SKIP=113；本轮新增 smoke R251 断言 1 条，PASS=357；FAIL 持续为 0。

## 二、专项静态验证

1. **补丁 129 零 fuzz**：在已叠加 27 个既有补丁的 Kodi 21.3 源树（copy of `r183-work/xbmc-e0614d7a6713369bbcfe42152223f1cdaec3dbf1`）上执行 `patch -p1 --fuzz=0 --dry-run --batch < kodi-129-r251-fix-eof-render-drain-loop.patch` → `checking file xbmc/cores/VideoPlayer/VideoPlayer.cpp` / `APPLY_OK`；补丁新增行 `return false;` 已由 smoke R251 断言，补丁加入顺序 `P_CMV40 → P_R249 → P_R251`。
2. **WiFi 配置脚本语法**：`sh -n projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh` 通过；lint.sh Shell 段（`bash -n`/`dash -n`/shellcheck）通过；`smp-affinity.sh` 显式映射 `dhdpcie:*`→CPU1(0x2)、`vdec-0`/`hdmi_aocec*`/`eth0`/`ir-meson`→CPU2(0x4)、`vdec-1`/`pre_di`/`xhci-hcd:usb1`/`afifo0`→CPU3(0x8)。
3. **modprobe 配置**：`dhdpci.conf` 仅 1 行 `options dhdpci`，尾部为 `allow_delay_fwdl=1 dhd_dpc_prio=0`；R251 注释与 `allow_delay_fwdl` 说明合并保留。预编译镜像模块 `dhdpci.ko`（103.20.56.42）`strings`/`readelf -S` 确认含 `parmtype=dhd_dpc_prio:int`、`__param` 段、`dhd_dpc_thread` 符号。
4. **firmware `config.txt` 追加逻辑**：用上游 6470abe `pcie/config.txt` 模拟 `makeinstall_target` 执行 CN sed + 两遍幂等追加，结果尾部为 `dpc_cpucore=1`、`l1ss=0`、`aspm=0`，每个 key 计数均为 1，`ccode=CN`、`regrev=0`、`country_list=CN:CN/0` 保留。
5. **版本/门禁口径**：`options` = `1.0.1R1beta98`；release-notes beta98 首行 beta98，含 R251 段与 beta97 及更早归档；Kodi patches 目录 28 个 `.patch`；`compile_check_all.sh`、`smoke-test-dune`、`tools/kodi-r243/test_volume_curve.py` 全部同步 28 补丁口径；README 同步版本/补丁表/文档导航。

## 三、本地未执行项（按既有约定由 WB 闭环）

- 真实 aarch64 交叉编译、Kodi 全量编译链接、固件镜像打包（含 `brcmfmac_sdio-firmware-aml` 重打 `config.txt`）、发布站点同步：本机无权威 Kodi 基线 tar / 构建目录 / 目标工具链，`compile_check_all.sh` 返回 3 SKIP。
- 真机验收（FEL ISO 片尾 5 秒退出、WiFi 长播无 soft lockup/SSH 稳定、`[dhd_dpc]` kthread 与 IRQ 亲和性生效、L1SS 关闭）见 `docs/wb-followup-R251.md` 第四、五节。

## 四、提交与推送

- 主提交与推送：`a0e75ddcc9`（`R251: 修复 FEL ISO 片尾 20 秒卡顿并治理 WiFi 软中断锁死（beta98）`），已推送 `github-dune:bike3097/dunehd-provision4k-firmware.git` `985cfbdd59..a0e75ddcc9`（`coreelec-21-cpm`）。

## WB 实跑回填（beta103 已发布，2026-12-26）

R251/WiFi DPC 线程化/CPU1 隔离、FEL EOF 补丁 129 已并入 beta103 由 WB 干净解包全量构建上线；compile_check 30 补丁零 fuzz/46/46、harness 68/0、smoke 480/0/29、lint 0/0、kdk 0/0、ci-local 11/0/0、内核全量 Image modules exit 0 无未知符号；另 WB 构建期发现 R254 关闭 `CONFIG_DEBUG_ATOMIC_SLEEP` 导致 `dhdpci.ko` 缺 `__might_sleep` 符号，已回退该项为 `=y` 并复验。
