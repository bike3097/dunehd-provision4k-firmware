# 未开发功能补齐：架构设计与实现说明

> 日期：2026-12-07
> 目标机：腾讯极光4 Pro（A4111 / S905X4-J / CoreELEC NG 4.9 / Kodi 21）
> 技能：系统架构师（架构要点）+ 编程专家（七步闭环实现与验证）
> 依据：`FEATURE_TRIM_VALIDATION.md` 🔨 未开发象限三项

## 1. 范围与能力边界（诚实分层）

原厂 Dune HD（Realtek RTD1619DR）的 🔨 三项，在当前 Amlogic 硬件上能力不同，本轮按"能做多少做多少 + 明确标注边界"落地：

| 项 | 原厂实现 | 本轮产出 | 能力等级 | 可实机验证 |
|----|---------|---------|---------|-----------|
| 设备指纹采集 + device-guard | 私有设备绑定 | `device-fingerprint.sh` + `device-guard.sh` + systemd service + allowlist 校验 | ✅ 完整实现 | ✅ 是 |
| VXP 画质增强 | Realtek VXP 硬件引擎 | `vxp-engine.sh` 档位引擎（Amlogic sysfs 近似） | 🟡 软件近似（非 1:1） | 🟡 部分（取决于内核节点） |
| ESS DAC / FIP 设置 | ESS DAC 芯片 + 前面板屏 | `ess-hw-detect.sh` 硬件探测抽象层 | 🟡 抽象骨架（4Pro 无硬件） | 🟡 返回 not_present |

**不做的事**：不伪造硬件效果、不写不存在的 sysfs 节点、不硬锁设备。

## 2. 架构要点（系统架构师输出）

**模式**：命令查询职责分离（CQS）+ 被动采集。三个独立 CLI 工具，一个 oneshot 系统服务，无常驻轮询、无网络、无并发状态。

```
┌─────────────────────────────────────────────┐
│  dune-settings 插件（Kodi GUI）              │
│   cat_video → VXP 档位 combo                │
│   cat_system → 指纹探测 / 绑定状态           │
│   cat_advanced → ESS/FIP 硬件探测            │
└───────────────┬─────────────────────────────┘
                │ subprocess 固定脚本+参数
┌───────────────▼─────────────────────────────┐
│  四个 CLI（source/*.sh，随插件打包）          │
│   device-fingerprint.sh  → 指纹 JSON/id      │
│   device-guard.sh        → enroll/check      │
│   vxp-engine.sh          → probe/preset      │
│   ess-hw-detect.sh       → 能力 JSON/--has   │
└───────────────┬─────────────────────────────┘
                │ 只读 /sys /proc/device-tree
┌───────────────▼─────────────────────────────┐
│  硬件层：Amlogic efuse / secure-monitor SN   │
│   / eMMC CID / MAC / TCA6507 LED / amvideo   │
└─────────────────────────────────────────────┘
```

### 模块职责与数据契约

| 模块 | 输入 | 输出契约 | 状态 |
|------|------|---------|------|
| `device-fingerprint.sh` | efuse/SN/CID/MAC（只读） | `dunehd-device-fingerprint/v1` JSON + SHA256 指纹 | 无状态 |
| `device-guard.sh` | 指纹 + allowlist | 状态 OBSERVE/ENROLLED/OK/MISMATCH | `/flash/device-guard*` 持久化 |
| `vxp-engine.sh` | 档位枚举 + sysfs | 档位偏好持久化 + 节点写入（存在才写） | `/storage/.config/vxp/preset` |
| `ess-hw-detect.sh` | I2C/声卡/display 节点 | `dunehd-ess-hw-detect/v1` 能力 JSON | 无状态 |

### 容量与可靠性

- 全部为一次性 shell 调用（<1s），无内存/CPU/带宽压力。
- 失败模式全部降级为"记录 + 返回"，不阻断 Kodi 启动——**吸取用户之前"皮肤残留导致进不去桌面"的教训，device-guard 采用软门禁，指纹不匹配只告警不锁机**。
- `SYSROOT` 覆盖读写根，四个工具都可 mock 测试（复用 `vs10-engine.sh` 已验证的范式）。

## 3. 关键设计决策

| 决策 | 取舍 | 理由 |
|------|------|------|
| device-guard 软门禁（非硬锁） | 放弃"强制绑定"，换取不因指纹变化变砖 | 刷机/换 eMMC 可能改变指纹；用户曾因配置残留进不去桌面 |
| 未注册=观察模式 | 不误报、不打扰新用户 | 首次刷机无 allowlist 属正常 |
| VXP 偏好始终持久化 | 即使无节点也档位可见 | 未来内核支持即可生效，当前不欺骗 |
| ESS 无硬件返回 not_present | 不做假设置项 | 4Pro 无 ESS/FIP，设置插件据此隐藏 |
| 指纹 SHA256 固定字段顺序 | 稳定可复现 | 字段拼接用 `key=value|` 定界，避免歧义 |

## 4. 验证证据（可证伪）

| 工具 | 测试场景 | 结果 |
|------|---------|------|
| device-fingerprint.sh | 完整字段/全空/重复调用 | JSON 合法、指纹稳定、空字段 bindable=false ✅ |
| device-guard.sh | OBSERVE→ENROLLED→OK→MISMATCH→reset | 全状态流转正确，MISMATCH rc=0 不阻断 ✅ |
| vxp-engine.sh | probe/list/dry-run/apply/current | 无节点优雅降级、有节点正确写入、偏好持久化 ✅ |
| ess-hw-detect.sh | 无硬件/有硬件/--has | not_present 与 present 正确、exit 0/1 正确 ✅ |
| default.py | AST + 12 字符串引用 | PASS ✅ |

编译期验证：见下方"编译与镜像验证"章节。

## 5. 未验证项（需在目标机实测）

- 真实 efuse/secure-monitor SN/eMMC CID 字段能否读出（沙箱无 ARM 硬件）
- VXP 档位写入的画质 sysfs 节点在实际内核是否存在（探针显示 4Pro 常见节点缺失，档位以偏好形式保留）
- device-guard.service 开机 oneshot 实际执行与 `/flash/device-guard.status` 生成

## 6. 使用方式

```sh
# 指纹
sh /usr/lib/coreelec/device-fingerprint.sh --probe
# 设备绑定注册（首次，人工确认后执行）
sh /usr/lib/coreelec/device-guard.sh --enroll
# 查看绑定状态
sh /usr/lib/coreelec/device-guard.sh --status
# 画质档位（Kodi 设置 → 视频 → 画质档位）
# 硬件探测（Kodi 设置 → 高级 → ESS DAC/FIP 硬件探测）
```

设置插件 GUI 入口：主界面 → 系统（设备指纹/绑定状态）、视频（画质档位）、高级（ESS/FIP 探测）。
