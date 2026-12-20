# R170 aarch64 ASan 全家桶复测回执

日期：2026-12-20
分支：`coreelec-21-cpm`
基线：`b566e36fc4`（含 R166–R170 全部源码修复 + R170 文档回执）
固件版本：1.0.1R1beta68

---

## 一、拉取与收敛

| 端 | 复测前 | 复测后 |
|---|---|---|
| 本地 | `36948f9aed` | `b566e36fc4` |
| GitHub | `b566e36fc4` | `b566e36fc4` |
| Gitee | `36948f9aed` | 待推送（本轮凭证缺失，见第五节） |

GitHub 新增 2 个纯文档提交（无分叉，快进合并）：

- `9b79d1503d` docs(R170): 回执测试计数与日志细节订正（57/58 计数、19/19、smoke 明细）
- `b566e36fc4` docs(R170): DuneRemote v1.3.5 APK 发布指向 GitHub 二进制目录 `DuneRemote/apk/`（不影响固件，APK 由远端协作者处理）

---

## 二、aarch64 ASan 全家桶结果

工具链：`gcc-aarch64-linux-gnu` 13.3.0、`qemu-aarch64` 8.2.2、sysroot `/usr/aarch64-linux-gnu`。

| 项目 | 结果 | 口径 |
|---|---|---|
| `scripts/asan-aarch64.sh` | **PASS（8 组参数）** | 交叉编译 `-fsanitize=address,undefined -static-libasan -static-libubsan`，qemu-aarch64 用户态运行，无 sanitizer 报错、无死循环 |
| `scripts/lint.sh -v` → host ASan+UBSan | **ok（8 组参数）** | 退出码不绑定时钟同步状态 |
| `scripts/lint.sh -v` → aarch64 cross+qemu | **ok（8 组参数）** | 同上 |
| `scripts/lint.sh -v` 汇总 | **FAIL=0 SKIP=0** | Python/Shell/C/Skin 全绿 |

---

## 三、其余门禁复测（零回归）

| 门禁 | 结果 |
|---|---|
| `scripts/smoke-test-dune` | PASS=402 FAIL=0 SKIP=29 |
| `scripts/verify-kdk` | errors=0 warnings=0 muted=6 PASS |
| `scripts/skin_button_contract.py` | PASS（78 checks） |
| `tools/emby-r146/compile_check_all.sh` | 19/19 通过 |
| `tools/emby-r146/run_tests.sh` | PASS=70 FAIL=0 |
| `tools/emby-r146/compile_check_dvl5.sh` | 2/2 通过 |
| `tools/fastvfs-harness/build_and_run.sh` | PASS=36 FAIL=0 |

---

## 四、产物 SHA 复核（站点与回执一致）

| 产物 | SHA-256 |
|---|---|
| beta68 tar | `0266ffac6a88ca60567d0b0c7d7f694b1504dc7e4526c59f95bbf2f8f6fb8955` |
| beta68 img.gz | `079a4b081c9ac59fad240b18992b5c4f0aaa921e7d5c1c4b92b24dc098d2f35d` |
| selftest v5.0 | `859fe9985b04a465edc5c40b2d7c8e1af68e2177ee797537725dbca3128e7533` |

站点 `index.html` 已按最新真机矩阵（v5.0、16 条）重新生成。

---

## 五、归档与遗留

- 本轮全部原始日志归档至 `docs/fix/logs/R170/asan-r170/`（9 个文件）。
- Gitee 落后 2 个文档提交：本轮推送时 `git credential` 无可用凭证（`could not read Username for 'https://gitee.com'`），历史 token 已脱敏清除。需用户提供有效 Gitee token 后补推；不影响固件与 GitHub 状态。
- 真机验收（16 条 checklist）由用户在设备侧完成，沙箱无真机不可覆盖。重点：第 16 条 beta68 向导/连按/冷启动字体 + selftest v5.0 的 20h 节、第 15 条 DV L5、第 5 条 FEL。

---

## 六、结论

**aarch64 ASan 全家桶 + 全部门禁复测零回归，beta68 固件版本可纳入真机测试阶段。** 等待用户真机验收结果与日志回传后再做最终归档收口。
