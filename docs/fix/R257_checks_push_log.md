# R257 检查与推送记录

版本：`1.0.1R1beta104`（源码修复，未 WB 构建）
基线：`1.0.1R1beta103`（提交 `a0bc1ae41e`）
日期：2026-12-26（Asia/Shanghai）

## 一、补丁与编译验证

| 项目 | 结果 |
| --- | --- |
| 内核补丁零 fuzz 应用 | 在 4.9.269 源码按 CoreELEC 顺序叠加既有 9 个设备补丁后，`patch -p1 --dry-run --fuzz=0 --batch < linux-14-r257-kernel-log-noise.patch`；14 文件全部成功，0 `.rej/.orig` |
| 媒体补丁零 fuzz 应用 | media_modules-aml `097866c9a45f` 先应用 003，再应用 004：`--dry-run --fuzz=0 --batch`；2 文件成功 |
| 内核配置 | 使用 `projects/Amlogic-ce/devices/Amlogic-ng/linux/linux.aarch64.conf` 复制到源码 `.config`，`make ARCH=arm64 olddefconfig` 与 `make prepare` exit 0（沙箱无 bc，使用本地等价 `timeconst.bc` 生成器，仅用于本地验证） |
| 内核全量构建 | `make -j2 ARCH=arm64 CROSS_COMPILE=... Image modules` exit 0；生成 `Image` 30,994,440 字节（SHA256 `832fa58241241804fe53533c668564ee36c48ea1b69f985fb80351908c134fbc`）、`vmlinux` 38,174,360 字节、866 个 `.ko`；全量告警 58 条（Amlogic 原有驱动），改动文件中仅 `tdm.c:1325` 原文件既有 unused variable 告警（不在本轮 hunk） |
| 内核对象编译 | `aarch64-linux-gnu-gcc 11.4.0`，`make -j2 ARCH=arm64 CROSS_COMPILE=...` 编译 14 个改动对象 exit 0；仅 `sound/soc/amlogic/auge/tdm.c` 出现原文件既有 `unused variable 'rtd'` 告警（非本轮新增） |
| 媒体模块编译 | `make M=.../media_modules-aml/drivers/common/media_clock modules` exit 0，生成 `media_clock.ko`（含 clkg12/amports_gate），0 warning/error（仅外部模块无 Module.symvers 提示） |
| DTS/DTB | `/home/user/.build/dtc`（DTC 1.4.5）`-I dts -O dtb` exit 0（仅既有 unit_address 类 warning）；新旧 DTB `dtc -I dtb -O dts` diff 仅 `dwc3@fde00000` 增加 `dr_mode = "host";`；87390 B，SHA256 `749912c18816469b587ca6d4c6e9c932cdd764d3bc4c8e0c1d2084fca94e4624`；`dtb.img` 与单板 DTB 字节一致 |
| 静态检查 | 见下节门禁 |

## 二、门禁复测

| 命令 | 第 1 轮 | 第 2 轮 |
| --- | --- | --- |
| `bash scripts/lint.sh -v` | rc=0，FAIL=0，SKIP=1（aarch64 交叉 ASan 工具不在 lint PATH；Python 51 项、Shell/C、kdk errors=0 warnings=0 全过） | rc=0，FAIL=0，SKIP=1（同左） |
| `bash scripts/smoke-test-dune` | rc=0，PASS=363，FAIL=0，SKIP=113（无 WB 构建产物镜像级判据） | rc=0，PASS=363，FAIL=0，SKIP=113（同左） |
| `bash scripts/audit-extra-scope.sh` | rc=0，FAIL=0，SKIP=3（ant-full/dtb-consistency/aarch64-asan 依赖缺失） | — |
| `python3 -B scripts/check-r219-dtb.py --selftest` | rc=0，DTC 1.4.5/1.7.0 通过 | — |
| `python3 scripts/verify-skin-clean.py` | rc=0，PASS（media 158 全部被引用等） | — |
| `python3 scripts/skin_button_contract.py` | rc=0，PASS（78 checks） | — |

## 三、本轮自查与边界

- 首轮 smoke 发现两处门禁未同步：R256 块仍读取 beta103 发布说明、R219 DTB 块仍断言旧 DTB SHA256；已同步为 beta104 / 新 DTB SHA256（749912c…），并补 `0 error` 文档 token 与 `ASoC: mux ... has no paths` / `fail to init PTP` 的 R257_FIXED_NOISE 覆盖，复测 PASS=363 FAIL=0。
- R257_FIXED_NOISE 使用 beta96 真机 dmesg 回放命中 48 行；其中真实 soft lockup / Call trace 3 行不被任何白名单吞掉，仍由 CRASH_SIG 判 FAIL。
- 已完成本地全量 `Image modules` 编译链接（rc=0，866 `.ko`）；未执行 WB 干净解包全量镜像构建与真机验证；真机验收见 `docs/wb-followup-R257.md`。
- 未修改：Kodi 补丁（仍 30 个）、皮肤 rc175、内核配置、预编译 WiFi `dhdpci.ko`、DuneRemote。

## 四、提交与推送

- 主提交：`e762d13c12`（`R257: 内核/媒体启动错误日志源头治理（beta104）`）
- 已推送：`a0bc1ae41e..e762d13c12` 至 `origin`（`github-dune:bike3097/dunehd-provision4k-firmware.git`）分支 `coreelec-21-cpm`
- 本文件回填提交紧随主提交之后推送