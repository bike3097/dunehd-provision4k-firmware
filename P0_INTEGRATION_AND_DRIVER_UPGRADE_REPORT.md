# P0 集成 + 驱动升级 + 蓝牙导入移植 报告

日期：2026-12-06　基线：`CoreELEC-cpm` / `avdvplus NG 21.3 / R10` / Linux `4.9.269` / S905X4(sc2) 腾讯极光 4Pro

## 一、需求与范围确认

用户要求：① AP6275P 灯条驱动改造成源码树 package；② 移植安卓蓝牙配对导入；③ 驱动升级到新版本。
经确认，升级范围限定为 **博通 WiFi/蓝牙固件 + TCA6507 灯条驱动 + 有线网卡 PHY**（不含第三方依赖库）。

## 二、三项任务的落地与关键决策

### 1. TCA6507 灯条驱动 —— 从源码编译升级 ✅

| 项 | 内容 |
|---|---|
| 原方案 | bxy 预编译 `leds-tca6507.ko`，绑定 `4.9.269` vermagic + 5 项 CONFIG，内核稍变即失效 |
| 新方案 | 启用内核主线 `drivers/leds/leds-tca6507.c`，`CONFIG_LEDS_TCA6507=m`，模块随内核编译 |
| 改动 | `linux.aarch64.conf`（两树）：`is not set` → `=m`；新增 device package `aurora4pro-led`（package.mk + modules-load.d conf）；options 加包 |
| 设备树 | 现有 DTB 已是 `ti,tca6507` + `led-blue@2(default-on)`，与主线驱动 `of_device_id` 匹配，无需改 DTB |
| 加载 | systemd-modules-load 读 `/usr/lib/modules-load.d/aurora4pro-led.conf`（`leds_tca6507`），与 `amlvideodri.conf` 同机制 |
| 验证 | 编译日志 `CC [M] leds-tca6507.o → LD [M] → INSTALL`；镜像内模块 vermagic=`4.9.269 SMP preempt mod_unload modversions aarch64`，天然匹配 |

**为何不照搬插件预编译 .ko**：源码编译 ABI 天然一致、随内核升级自动重建、无外部二进制依赖，是真正的"升级"。

### 2. 安卓蓝牙配对导入移植 ✅

把 forbxy `script.aurora_6s_helper` 的用户态导入链路整体移植进自研 `script.dune-settings`：

- 新增 `source/bluetooth_import/`（11 MB）：`bluetooth/` 13 个 Python 模块（fscrypt / TEE-Keymaster / Bluedroid→BlueZ 配对转换 / 地址对齐）、`emmc/` 依赖组（含 ampart vendor）、`native/full-manifest`（aarch64 静态工具）、`ui.py`（Kodi 原生 dialog）。
- `default.py`：系统分类新增「导入安卓蓝牙配对」「恢复原 CE 蓝牙地址」两个 action；新增 `sys.argv` 直达入口 `bluetooth-import` / `bluetooth-address-restore`；用 `importlib.util` 按路径加载，不改全局 sys.path。
- 修正迁移路径：`ui.py` 的 `WORKER` 指向新目录。

**检测**：py_compile（49 模块全过）/ ruff / mypy / bandit（我改动的 default.py+ui.py 全通过）。vendored 上游模块保留原样（含独立 LICENSE/provenance，涉及加密逻辑，不改动是正确的工程决策）。kdk addon validate 的新增告警均来自 vendored 代码（Kodi 官方 repo 规则对嵌入式 bundled 工具的误报）；我引入的 `py.sys-path` 已消除。

### 3. 驱动升级 —— 基于证据的差异化处理 ✅

| 部件 | 当前镜像 | 原厂 4Pro | 处理 |
|---|---|---|---|
| WiFi 固件 | PCIe 版 `fw_bcm43752a2_pcie_ag.bin` 908K，CoreELEC 2025-01 commit | 829K，2021 | **保持**：当前更新，替换是降级 |
| 蓝牙 HCD | 通用 `sLNA iLNA` / `0021.0023` / 58K | 专用 `dLNA` / `1000.1000` / 73K | **升级到原厂专用版** ✅ |
| 有线 PHY | stmmac + PHYLIB 最新，硬件百兆上限 | 同 | **保持**：已是最新，无法虚假升级成千兆 |

蓝牙 HCD 升级实现：原厂 HCD 放入固件包 `files/BCM4362A2.hcd`；`makeinstall_target` 按 `DEVICE=Amlogic-ng` 条件覆盖（该构建已型号级绑定仅 4Pro），原 CE 版另存 `BCM4362A2.hcd.ce-default` 备份。回退方法：拷回 `.ce-default` 覆盖 `BCM4362A2.hcd`。

## 三、编译与冒烟测试

- `make release`：326/326 步，EXIT=0，耗时 14m21s，无错误/警告；日志 `cache/p0-build/release.log`。
- `dune-settings` 增量重装（删 install stamp）：EXIT=0，日志 `release2.log`，确保镜像内 default.py 与源码一致（importlib 版）。
- `make image`：生成可烧录镜像。
- **冒烟测试 13/13 通过**（`cache/p0-build/verify_p0_build.sh`，从最终 `.system` squashfs 回读）：TCA6507 模块+vermagic、加载配置、蓝牙导入全套文件、原厂 HCD+CE 备份、PCIe WiFi 固件、官方设置/皮肤清除不回归。

## 四、变更清单与回退

- 完整变更清单：`cache/p0-build/change-manifest.md`。
- 改动前备份：`backup/p0-integration-20261206124341/`（内核 conf + dune-settings 全目录）。
- 两棵源码树（主树 + 构建树）关键改动已同步一致；`options` 中 `DISTRONAME` 的历史差异未动（构建树为 `DuneHD`，是实际编译值）。
- 回退：删除 `aurora4pro-led` 包并把 `CONFIG_LEDS_TCA6507` 改回 `is not set`；恢复备份的 dune-settings；HCD 用 `.ce-default` 覆盖。

## 五、可复现命令

```sh
# 校验镜像
sh /workspace/blu-ray-player-system-backup/cache/p0-build/verify_p0_build.sh [.system 路径]
# 查看编译日志
tail -f /workspace/blu-ray-player-system-backup/cache/p0-build/release.log
```
