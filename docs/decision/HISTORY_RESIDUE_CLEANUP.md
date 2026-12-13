# Phase G — 历史残留清理（极简蓝光机 / 腾讯极光4 Pro）

> 日期：2026-12-05
> 基线：`CoreELEC-cpm/`（NG 4.9）+ 工作区根
> 目标：清理前几轮（Phase E 驱动裁剪 / Phase F 依赖裁剪 / 皮肤 P0-P5 / Ant 审计）留下的**配置死引用、孤儿补丁、临时文件与缓存**
> 方法：系统化定位（先取证后删除）+ 编程专家（全量备份、可回滚、最小完整、回归验证）

---

## 1. 取证：残留分三类

| 类别 | 具体项 | 证据 | 判定 |
|------|--------|------|------|
| **配置死引用** | `distributions/CoreELEC/options` 的 `ADDITIONAL_DRIVERS` 默认列 15 包，其中 13 个源码已删 | 逐包 `find` 确认 13 包目录不存在；设备 `Amlogic-ng/options:135` 已覆盖为 `gpu-aml media_modules-aml` | 删（收敛默认值）|
| **孤儿内核补丁** | `patches/RTL8812AU/`(5.15.119)、`patches/RTL8822BU-aml/`(5.15.78) | 内核补丁链 `PKG_PATCH_DIRS="$LINUX"`=amlogic-4.9；全树 .mk/options/sh 零引用；对应驱动包已删；补丁版本 5.15 与 4.9 内核不匹配 | 删 |
| **临时 .bak** | 7 个（scripts 4 / device-guard 2 / options.bak 1）| 正式文件均健在，bak 为编辑过程快照 | 删（先备份）|
| **可重建缓存** | 8 个 `__pycache__`/`.ruff_cache`/`.mypy_cache` | Python/静态检查自动生成 | 删（无需备份）|
| **有意回滚备份** | `backup/` 下 deps/driver/ant-audit/home-*/skin-* 等 | 前几轮的回滚保险 | **保留不动** |

> 关键证据：两个孤儿补丁是 **kernel 5.15.x** 残留（NE/NO 时代），当前 NG 内核为 `amlogic-4.9`——版本与内核链双重不匹配，确认无引用价值。

---

## 2. 清理清单（18 项）

| 类别 | 数量 | 内容 |
|------|------|------|
| 配置死引用 | 1 | ADDITIONAL_DRIVERS 15 包 → 收敛为 `gpu-aml media_modules-aml`（-13 引用）|
| 孤儿补丁 | 2 | patches/RTL8812AU、patches/RTL8822BU-aml |
| 临时 .bak | 7 | autostart×2、pack-all×2、device_guard.sh、test_device_guard.sh、options.bak |
| 缓存 | 8 | __pycache__×6、.ruff_cache、.mypy_cache |

---

## 3. 执行与回滚

```sh
bash scripts/clean-history-residue.sh --dry-run    # 只看（已执行，存 cache/residue-dryrun.txt）
bash scripts/clean-history-residue.sh --apply      # 备份后删除（已执行）
bash scripts/clean-history-residue.sh --restore    # 从备份还原（配置+补丁+bak；缓存不还原）
```

- 备份：`backup/history-residue-backup/`（config/ 1 文件 + patches/ 2 文件 + bak-files/ 7 文件 + `removed_manifest.txt` 18 条）
- git 双保险：`CoreELEC-cpm/` 为 git 仓库，`git checkout -- <path>` 可恢复配置与补丁
- 审计取证：`cache/history-residue-audit.md`；回归证据：`cache/residue-regression.txt`

---

## 4. 验证结果（全绿）

| 验证项 | 结果 |
|--------|------|
| 配置死引用清零 + 与设备 options 一致 | ✅ 两处均为 `gpu-aml media_modules-aml` |
| 工作区残留扫描（bak/缓存） | ✅ 0（backup/ 内备份为有意保留）|
| 备份 ↔ manifest 一一对应 | ✅ 18=18（config 1 / 补丁 2 / bak 7 / 缓存 8）|
| device-guard 测试 | ✅ 9/9 |
| VS10 引擎测试 | ✅ 9/9 |
| Python 运行时全家桶 | ✅ 10/10 |
| 皮肤焦点门禁三树 | ✅ 3/3 |
| 三树一致性（主树 vs 包树） | ✅ 零差异 |
| 核心保留包健在 | ✅ gpu-aml / media_modules-aml / kodi-theme-dunehd |

---

## 5. 说明与边界

- **只清理"已删包的死引用/孤儿补丁/临时快照"**，不触碰任何仍在构建闭包内的包；核心 DV 硬解、GPU、DuneHD 主题、JRE、驱动白名单全部保留。
- **发行版默认值改为与设备一致**：因 Amlogic-ng 设备 options 本就覆盖该值，正常构建零影响；改默认值只是消除发行版层的配置歧义与误用风险。
- **缓存不还原**：`--restore` 不恢复 `__pycache__` 等，它们会在下次运行时自动重建。
- **待实机**：完整固件编译（沙箱受 root 限制 + 工具链下载未跑）；实机确认无驱动加载回归。

---

## 6. 与前几轮的关系

```
Phase E 驱动源码裁剪（-52 驱动包）
   └─ 遗留：发行版默认 ADDITIONAL_DRIVERS 仍列已删包  ← 本轮清理
Phase F 依赖库裁剪（-176 包）
   └─ 遗留：genbuildplan 死引用警告（Phase E 历史）  ← 本轮部分消除
皮肤 P0-P5 / Ant 审计
   └─ 遗留：.bak 临时快照 + Python 缓存              ← 本轮清理
```
