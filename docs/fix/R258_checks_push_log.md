# R258 检查与推送记录

版本：`1.0.1R1beta105`（源码修复，未 WB 构建）
基线：`1.0.1R1beta104`（提交 `4c9875aef1`）
日期：2026-12-26（Asia/Shanghai）

## 一、补丁与编译验证

| 项目 | 结果 |
| --- | --- |
| 内核补丁零 fuzz 应用 | 在 pristine Amlogic 4.9.269（`/tmp/linux-r257`）执行 `patch -p1 --dry-run --fuzz=0 --batch`：`linux-15-r258-vrtc-probe-fix.patch`（1641 B）、`linux-16-r258-tca6507-ctl-gpio.patch`（1319 B）、`linux-17-r258-adc-keypad-remove-fix.patch`（455 B）均成功，0 fuzz、0 `.rej/.orig`；三补丁各只改 1 个文件 |
| 内核对象编译 | `aarch64-linux-gnu-gcc 11.4.0`（`/tmp/crossbin`）`make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- drivers/amlogic/vrtc/aml_vrtc.o drivers/leds/leds-tca6507.o drivers/amlogic/input/keyboard/adc_keypad.o` exit 0，0 warning / 0 error |
| 内核全量构建 | `/tmp/linux-r257-work` 叠加 R258 三补丁后 `make -j2 ARCH=arm64 CROSS_COMPILE=/tmp/crossbin/aarch64-linux-gnu- Image modules` exit 0；`Image` 30,994,440 B（SHA256 `8cddda2b32b7d224f3977959de6aa21a78ce3adee5f3ebac59520045ea61c3c3`）、`vmlinux` 38,174,280 B、866 个 `.ko`；全量告警 58 条均为既有 Amlogic 驱动，三个改动文件 0 warning / 0 error；增量重编 `adc_keypad.o` 后再次链接 `Image modules` exit 0 |
| DTS/DTB | `/home/user/.build/dtc`（DTC 1.4.5）`-I dts -O dtb` exit 0（仅既有 simple_bus_reg/__symbols__ 类 warning）；新旧 DTB `dtc -I dtb -O dts` diff 仅 `rtc`、`dwc3@fde00000` 两属性、`tca6507@45` `ctl_gpio`、`adc_keypad` 四处；87972 B，SHA256 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`；`dtb.img` 与单板 DTB 字节一致 |
| 静态检查 | 见下节门禁 |

## 二、门禁复测

| 命令 | 第 1 轮 | 第 2 轮 |
| --- | --- | --- |
| `bash scripts/lint.sh -v` | rc=0，FAIL=0，SKIP=1（Python 51 项、Shell、C、kdk errors=0 warnings=0 全过；交叉 ASan 工具不在 lint PATH） | rc=0，FAIL=0，SKIP=1（同左） |
| `bash scripts/smoke-test-dune` | rc=0，PASS=364，FAIL=0，SKIP=113（无 WB 构建产物镜像级判据） | rc=0，PASS=364，FAIL=0，SKIP=113（同左） |
| `bash scripts/audit-extra-scope.sh` | rc=0，FAIL=0，SKIP=3（ant-full/dtb-consistency/aarch64-asan 依赖缺失） | — |
| `python3 -B scripts/check-r219-dtb.py --selftest` | rc=0，DTC 1.4.5/1.7.0 通过 | — |
| `python3 scripts/verify-skin-clean.py` | rc=0，PASS（include 58 全部使用、media 158 全部被引用等） | — |
| `python3 scripts/skin_button_contract.py` | rc=0，PASS（78 checks） | — |

## 三、本轮自查与边界

- 首轮 smoke 发现三处门禁同步遗漏并已修复：① R257 块中 `docs/wb-followup-R257.md` 的历史版本 token 被全局升版成 beta105（回退为 beta104，历史文档不改）；② R227/R228 块用正则 `SELFTEST_VER="6\.5"` 检查自检版本，同步为 `6\.6`；③ R258 新增 20r mock 测试未创建 `proc/bus/input` 子目录，导致写 mock `devices` 失败，补齐后 PASS。最终两轮全过。
- 自查阶段在激活 `adc_keypad` 后复核驱动生命周期，发现 `meson_adc_kp_remove()` 在 `input_unregister_device()` 后重复 `input_free_device()`（4.9 input core 会在 unregister 时释放），追加 `linux-17-r258-adc-keypad-remove-fix.patch`（455 B）修复，设备内核补丁总数 13；同步更新 release notes、README、WB 交接单与 smoke 门禁。
- 首轮 lint 在 20r 加入后即通过（FAIL=0 SKIP=1）；三补丁及文档最终同步后再次跑两轮 lint/smoke，见上表。
- 未执行 WB 干净解包全量镜像构建与真机验证；真机验收见 `docs/wb-followup-R258.md`。
- 未修改：Kodi 补丁（仍 30 个）、皮肤 rc175、预编译 WiFi `dhdpci.ko`、DuneRemote、media_modules 补丁（仍 2 个）。

## 四、提交与推送

- 主提交：`9f527efedd`（`R258: 原厂 4Pro 固件内核与 DTS 对齐（beta105）`）
- 已推送：`4c9875aef1..9f527efedd` 至 `origin`（`github-dune:bike3097/dunehd-provision4k-firmware.git`）分支 `coreelec-21-cpm`
- 本文件回填提交紧随主提交之后推送