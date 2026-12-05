# device-guard — 腾讯极光4 Pro (A4111) 设备绑定门禁

> **硬约束**：最终固件只能在腾讯极光4 Pro (A4111) 上运行，其余盒子无法使用。
> **本目录状态**：骨架已建立（schema / allowlist 模板 / 采集脚本 / 校验逻辑），
> 指纹值需 Phase 1 在目标机实机采集后填入，四层门禁在 Phase 3 植入启动链。

## 一、绑定策略（已拍板）

| 项 | 决策 |
|----|------|
| 绑定粒度 | **型号级**（默认）：只允许 A4111 型号运行，同型号任意个体可用 |
| 强度 | **L1 U-Boot + 镜像签名（启用）** + L2/L3/L4 |
| 失败策略 | **静默阻断**：非 A4111 停在授权提示，不进 Kodi |
| 可信根 | eMMC manfid/name（出厂固化）+ Broadcom PCIe VID:DID（硬件枚举） |
| 不可依赖 | DTB model（可被 dtb.img 覆盖） |

> 若后续要"一机一码"：把 `binding_scope` 改为 `unit`，采集个体唯一 ID 的 SHA256，
> 扩展 `check_unit_scope()` 即可，架构不变（见 DEVELOPMENT_PLAN.md §1）。

## 二、目录结构

```
device-guard/
├── README.md                    本说明
├── fingerprint.schema.json      指纹字段规范（JSON Schema draft-07）
├── allowlist.json               白名单模板（值待实机采集）
├── collect-fingerprint.sh       实机采集脚本（目标机运行）
├── files/
│   └── device_guard.sh          核心校验逻辑（L2/L4 共用，纯 POSIX sh）
└── tests/
    └── test_device_guard.sh     模拟测试（不依赖真机）
```

## 三、四层门禁架构

| 层 | 位置 | 时机 | 强度 | 本骨架对应 |
|----|------|------|------|-----------|
| L1 | U-Boot | 加载内核前 | ★★★★★ | 决策已定，Phase 3 重编 bootloader 实现 |
| **L2** | initramfs | 挂载 rootfs 前 | ★★★★☆ | `files/device_guard.sh` 主力门禁 |
| L3 | 内核层 | 驱动探测 | ★★★☆☆ | Phase 3 按 dtb compatible / cmdline 校验 |
| **L4** | autostart.sh | Kodi 启动后 | ★★☆☆☆ | `files/device_guard.sh` 应用兜底（仅日志/提示） |

四层共用**同一份 allowlist** 与**同一套比对逻辑**（本骨架的 `device_guard.sh`），保持单一可信来源。

## 四、实机采集流程（Phase 1，一次性）

```bash
# 1. 目标机 A4111 用 CoreELEC U 盘启动，进入 shell
# 2. 运行采集脚本，生成 fingerprint.json
sh collect-fingerprint.sh > fingerprint.json

# 3. 核对 fingerprint.json（禁止 UNREADABLE / TODO 占位）
cat fingerprint.json

# 4. 将型号级字段填入 allowlist.json（替换 TODO 占位符）
# 5. 把 allowlist.json 编译进只读启动链（initramfs / bootloader 环境），
#    不要放在 /storage 等可写分区
```

**个体级（可选）**：额外采集 eMMC CID / eFuse Chip ID / MAC，取 SHA256 填入 `unit_scope`，
`binding_scope` 改为 `unit`（不明文存储唯一 ID）。

## 五、集成点（Phase 3 实施）

### L2 initramfs（主力）
```
在 initramfs 的挂载 rootfs 之前插入：
  sh /etc/device-guard/device_guard.sh /etc/device-guard/allowlist.json --verbose || {
    echo "设备未授权：本固件仅适用于腾讯极光4 Pro (A4111)"
    # 停在这里，不挂载 rootfs，不进 Kodi
  }
```

### L4 autostart.sh（兜底）
```
在 scripts/autostart.sh 开头插入：
  sh /storage/.config/device-guard/device_guard.sh \
     /storage/.config/device-guard/allowlist.json --verbose || \
     logger -t aurora "设备绑定校验失败（L4 兜底）"
```

## 六、测试（不依赖真机）

```bash
sh tests/test_device_guard.sh
```

测试覆盖：allowlist 不存在（开发态放行）、字段匹配（通过）、字段不匹配（阻断）、
非 BCM PCIe（阻断）、个体级跳过（型号级模式）。

## 七、反绕过边界（诚实说明）

| 攻击 | 防护 | 有效性 |
|------|------|--------|
| 换 dtb.img | 可信根在 eMMC/eFuse，不在 DTB | ✅ 无效 |
| 改 /storage 配置 | allowlist 编译进只读启动链 | ✅ 无效 |
| 替换 initramfs | L1 U-Boot + 签名（若启用） | ⚠️ 需 L1 才能完全防 |
| 硬件级 eFuse 重熔 | — | ❌ 无法防（成本极高） |

> **结论**：无 Secure Boot 签名链无法绝对防刷。L2+L3+L4 覆盖日常场景（U 盘插别的盒子直接用）；
> 对抗蓄意替换 ramdisk 必须启用 L1 U-Boot + 镜像签名（已决策启用，Phase 3 实施）。

## 八、待实机（无法在沙箱完成）

- [ ] 采集 eMMC manfid/name、PCIe VID:DID、eth internal_phy、DTB model 真实值
- [ ] 核对 eFuse Chip ID 读取节点（个体级）
- [ ] L2/L3/L4 门禁实机验证：目标机正常、其他型号被拒、换 dtb 无效
- [ ] L1 U-Boot 签名链实施与验证
