# 已知边界处置报告 — 腾讯极光4 Pro 蓝光机定制固件

> 用**系统化问题定位 + 系统架构师 + 编程专家**三技能，把散落在各文档的"需实机确认/风险/已知边界"收敛为可执行的闭环清单。
> 处置日期：2026-12-05 · 对象：CoreELEC 21.3-Omega / 内核 5.4.210 / 目标机 A4111（S905X4-J）

---

## 一、边界总览与分类

| 编号 | 边界 | 分类 | 本轮处置 |
|------|------|------|---------|
| **B1** | device-guard TODO 占位误锁死所有设备 | 🔴 真 bug | ✅ **已修复**（沙箱闭环） |
| **B2** | dovi.ko vermagic 5.4.61 vs 内核 5.4.210 + MODVERSIONS | 🔴 必失败 | ✅ **已修复**（改走内核原生 DV） |
| **B3** | BD-J 交互菜单缺 JRE | 🟡 可配置 | ✅ **已决策**（默认不打包，减肥优先；启用法入预案） |
| B4 | PCIe BCM43752 WiFi 枚举 | ⚪ 需实机 | 结构化预案（判定/期望/Plan B） |
| B5 | 千兆网口 external_phy 协商 | ⚪ 需实机 | 结构化预案 |
| B6 | L1/L2/L3 设备绑定门禁实机验证 | ⚪ 需实机 | 结构化预案（含真实指纹采集） |
| B7 | 字体渲染/长文本折行显示 | ⚪ 需实机 | 结构化预案 |
| B8 | Dune 设置页 1:1 自绘 | ⚪ 需实机+深水区 | 诚实标注：需单独立项+实机截图取证 |
| **B9** | VS10/cpm 内核基线与向下兼容 | 🟡 决策点 | ✅ **已评估**（cpm 无 5.15 版；三层不可向下兼容；正确方向是 NG 4.9，见 VS10_ENGINE.md §7）|

> **原则**：能沙箱闭环的不推给实机（B1/B2/B3）；无法测量的外部状态只给**判定方法 + 回退**，不伪装成"已解决"（B4-B8）。B9 已完成可行性取证，方向决策待用户确认。

---

## 二、已修复边界（B1/B2/B3）证据

### B1 — device-guard TODO 占位误锁死 ✅

- **现象**：`allowlist.json` 5 个字段全是 `TODO: ...` 占位；`device_guard.sh` 只把 `UNREADABLE` 当"未采集"，TODO 字符串进入比对 → 真实硬件值必然不等 → **目标机 A4111 刷机后也被阻断启动**。
- **复现**（沙箱实跑）：`json_get emmc_manfid` 读出 `TODO: 读取 /sys/...`，判定进入比对分支 → 阻断。
- **根因**：未采集占位识别不完整（缺 TODO 前缀）。
- **修复**：新增 `is_unset()`，把 `""`/`UNREADABLE`/`UNSET`/`TODO`/`TODO:*` 统一视为未采集跳过；3 处字段判定全部改用它。
- **验证**：`test_device_guard.sh` 新增 2b（全 TODO 放行）、2c（混合占位：真值匹配放行/不匹配阻断）两态；全测试 **PASS=9 FAIL=0**。
- **风险/回滚**：真值字段仍严格比对，安全性不降级；原件 `.bak` 可回滚。
- **文件**：`device-guard/files/device_guard.sh`、`device-guard/tests/test_device_guard.sh`

### B2 — dovi.ko 双重版本不匹配 ✅

- **现象**：`autostart.sh` 裸 `insmod dovi.ko` 静默失败，DV FEL 实际不可用。
- **证据**：
  - dovi.ko vermagic = `5.4.61-android11-2-01729-g196c0250be55 SMP preempt mod_unload modversions aarch64`
  - 内核 `5.4.210` + `CONFIG_MODVERSIONS=y`（`linux.aarch64.conf:673`）
  - **内核已内置原生 DV**：`CONFIG_AMLOGIC_MEDIA_ENHANCEMENT_DOLBYVISION=y`（:6238）+ `CONFIG_DOLBY_FW=y`（:6462）
- **根因**：把 Android 厂商 `.ko` 当成 CoreELEC DV 加载路径，方向错误——CoreELEC 的 DV 在内核里，无需 dovi.ko；且 vermagic 与符号 CRC 双重不符，强加载必失败。
- **修复**：
  - `scripts/autostart.sh`：移除裸 insmod，改为检测内核原生 DV 节点；force 加载降级为 `AURORA_FORCE_DOVI=1` 显式开关（默认关，注明内核崩溃风险）。
  - `scripts/pack-all.sh`：其生成的 `/init` 在启动早期用 `insmod --force-vermagic --force-modversion` 强加载 dovi.ko（比 autostart 更早、崩溃风险更高），改为内核原生 DV 检测、不再强加载；VERSION 说明同步更新。
- **验证**：两文件 `sh -n` 通过；grep 断言裸 insmod 已移除；仅 `autostart.sh` 保留默认关闭的 force 实验开关（预期）。
- **风险/回滚**：FEL 是否真正生效仍需实机播放双层片确认（见 B2 实机预案）；两文件均有 `.bak` 可回滚。
- **文件**：`scripts/autostart.sh`、`scripts/pack-all.sh`

### B3 — BD-J 菜单缺 JRE ✅（决策）

- **事实**：源码已有 `jre.zulu`（"JRE for BD-J menus"，`PKG_IS_ADDON=yes`，约 50MB）+ `jre-libbluray`；全仓无 `ADDITIONAL_ADDONS` 引用点 → 默认不打包。
- **决策**：**默认不打包**，理由：① 用户核心诉求是"减肥"，JRE 是最大单块增量；② 蓝光原盘/BDMV/ISO 播放（libbluray）已可用，仅交互菜单受影响；③ Dune 私有 `bluco.jar` 本就无法复用。
- **权衡代价**：无 JRE 时部分原盘的弹出式 BD-J 交互菜单不可用（线性播放正常）。
- **启用方式（如需）**：见 B8 预案。已同步修正 `FUNCTION_COMPARISON.md` 三处过时表述。
- **文件**：`FUNCTION_COMPARISON.md`

---

## 三、实机边界预案（B4-B8）

> 统一格式：**判定命令 → 期望值 → 失败判定 → Plan B（回退/替代）→ 取证路径**。所有命令在目标机 A4111 的 CoreELEC shell 执行。

### B4 — PCIe BCM43752 WiFi 枚举

| 项 | 内容 |
|----|------|
| 判定命令 | `lspci -nn \| grep -i 14e4`；`ip link show`；`dmesg \| grep -iE 'brcmfmac\|brcm\|firmware'`；`lsmod \| grep brcm` |
| 期望值 | 枚举出 `14e4:xxxx`（BCM43752）；`brcmfmac` 加载；`wlan0` 出现；无 `Direct firmware load failed` |
| 失败判定 | 无 PCI 设备 = DTS PCIe 未Enable/reset GPIO 错（回看 DTS_ANALYSIS.md 的 GPIOX_3 修复）；有设备无驱动 = firmware 缺失或 `CONFIG_BRCMFMAC_PCIE` 未生效 |
| Plan B | 走外挂原厂 `dhdpci.ko`（已在 `autostart.sh` 保留加载位）+ 对应 `brcmfmac` firmware；或退回 USB WiFi（需重新引入驱动，违背减肥，不推荐） |
| 取证 | `dmesg > /storage/dmesg-wifi.txt`、`lspci -nn > /storage/lspci.txt` |

### B5 — 千兆网口 external_phy 协商

| 项 | 内容 |
|----|------|
| 判定命令 | `ethtool eth0 \| grep -iE 'Speed\|Duplex\|Link'`；`dmesg \| grep -iE 'dwmac\|ethernet\|phy\|rgmii'` |
| 期望值 | `Speed: 1000Mb/s`、`Duplex: Full`；无 phy 探测失败 |
| 失败判定 | 仅 100M 或无链路 = `&ethmac` PHY 模式/DTS 与原厂 `internal_phy=2`/`phy-handle` 语义不符 |
| Plan B | 按原厂 DTB 恢复 `internal_phy=<2>` 显式覆盖（DTS_ANALYSIS.md 已分析），改 `phy-mode=rgmii` 的 tx/rx delay；换 `external_phy`→`internal_phy` 路径重编 DTB |
| 取证 | `ethtool eth0 > /storage/ethtool.txt`、`dmesg > /storage/dmesg-eth.txt` |

### B6 — L1/L2/L3 设备绑定门禁 + 真实指纹采集

| 项 | 内容 |
|----|------|
| 判定命令 | ① 目标机采集：`sh collect-fingerprint.sh > /storage/fingerprint.json`；② 逐字段核对无 `UNREADABLE`/`TODO`；③ 把真值填入 `allowlist.json` 编译进只读链；④ L2 测试：目标机正常进 Kodi，换另一型号盒子被阻断；⑤ 换 dtb.img 测试：仍按 eMMC/PCIe 判定，不被绕过 |
| 期望值 | 目标机 4 项指纹（manfid/name/PCIe VID:DID/DTB model）均有真值；目标机放行、异型号阻断、换 DTB 无效 |
| 失败判定 | 指纹含 UNREADABLE = sysfs 节点路径与预期不符（需修正 collect-fingerprint.sh 路径）；异型号未阻断 = is_unset 误判或 allowlist 未进只读链 |
| Plan B | eMMC 节点不可读 → 退回 eMMC CID SHA256（个体级，`unit_scope`）；L2 被绕过风险 → 启用 L1 U-Boot + 签名（已决策，Phase 3 实施） |
| 取证 | `fingerprint.json`、门禁 verbose 日志、异型号阻断截图 |
| 关联 | B1 已确保 TODO 占位不会误锁死；本项是真值填充与四层植入 |

### B7 — 字体渲染/长文本折行

| 项 | 内容 |
|----|------|
| 判定命令 | 目标机进 `skin.dunehd` 主界面/设置页/详情页，目视：中英双语是否重叠、长文本（如"Music and Radio / 音乐和广播"）是否折行错位、字体是否缺字方框 |
| 期望值 | 双语标签完整显示不截断；按钮文字居中；无豆腐块缺字 |
| 失败判定 | 折行错位 = `Font.xml` 字号/label 宽度不足；缺字 = 字体文件不含中文字形 |
| Plan B | 调 `1080p/Font.xml` 字号 + Home.xml label `width`/`font`；中文字形缺失则替换 `fonts/NotoSans-CondensedMedium.ttf` 为完整 CJK 字体 |
| 取证 | 主界面/设置页/详情页截图存 `backup/verify/` |

### B8 — Dune 设置页 1:1 自绘（深水区）

| 项 | 内容 |
|----|------|
| 现状 | 皮肤已把入口改名为 "Setup / 设定" 并指向 `ActivateWindow(Settings)`；但 Kodi 原生设置窗口内部结构仍为 Kodi/CoreELEC 的，非 Dune 私有设置页 |
| 为何本轮不做 | ① 缺 Dune 设置页**布局证据**（仅有 83 条翻译文本 + 图标，无窗口结构/截图）；② 自绘整个 Settings 窗口属大工程（SkinSettings + 大量 group/list 控件）；③ 与"前期精简为主"方针冲突 |
| 立项前置 | 需先在目标机对 Dune 原厂设置页**逐级截图取证**，产出窗口树与控件清单，才能 1:1 还原 |
| 可选缓解 | 若只需"像 Dune"，可在皮肤内用 `SkinSettings` 做外观贴近的自定义设置页（非 100% 结构一致），作为独立后续任务 |
| BD-J JRE 启用（附） | 如需完整 BD-J 菜单：在 `options` 的 `ADDITIONAL_PACKAGES` 加 `jre.zulu`，并确认 `KODI_BLURAY_SUPPORT=yes`；代价约 +50MB，与减肥冲突，按需决策 |

---

## 四、仍待实机（无法在沙箱完成，诚实披露）

B4 WiFi 枚举 · B5 千兆网口 · B6 门禁真值+四层植入 · B7 字体显示 · B8 设置页自绘取证 · B2 的 FEL 播放验证 · B9 的基线迁移方向决策（守 NE 5.4 / 迁 NG 4.9）。

> 沙箱已完成：B1/B2/B3 的代码修复与静态验证（测试 9/9、语法 4/4、引用点 grep 0 残留）。所有实机项均给出可执行判定与回退，不含"应该可以"式臆断。

---

*本报告随实机验证结果更新。修复证据文件：`device-guard/tests/`（测试输出）、`scripts/autostart.sh`（DV 路径）、本文档各节。*
