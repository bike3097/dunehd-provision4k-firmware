# dovi.ko / dovi5.ko 逆向裁决与开箱即用优化报告

> 日期：2026-12-07 · 目标机：腾讯极光 4 Pro（A4111 / S905X4-J / **内核 4.9.269** / CoreELEC NG21.3）
> 技能：dev-expert-pro（工程根因方法）+ reverse-engineer-anything（REA 静态取证）
> 合规：目标为用户自有固件；分析 Amlogic 公开分发的 DV 驱动 blob 的加载兼容性（让合法 DV 播放可用），属互操作性/兼容性静态取证，非破解 DRM、非窃取商业秘密 → 合规通过。

---

## 1. 关键认知纠正：镜像里一个 dovi.ko 都没内置

用户表述"内置 dovi.ko 和 dovi5.ko 来自第三社区"——逆向调查显示**与认知不符**：

| 位置 | 状态 |
|---|---|
| `extra/dovi.ko`、`kernel/vendors/dovi.ko`、`backup/dovi/*.ko` | 源码/备份目录，**未进镜像** |
| `image/system/usr/lib/coreelec/dovi-loader` | 镜像只有 loader 脚本，无任何 .ko |
| `dovi5-prepare` 包 | 源码里有完整实现，但**从未加入 `ADDITIONAL_PACKAGES`**、无 stamp、无产物 → 从来没被编译进镜像 |
| 运行时 | `dovi-loader.sh` 的 dovi5 分支永远走"no prepared dovi5 module"（因为没有 prepare 服务）；dovi 分支从 Android 分区找 blob，找不到 → **DV 降级成 HDR** |

即当前固件开箱 **DV 不可用**：既没内置 blob，负责 patch 的服务也没进构建。这是本轮要解决的核心问题。

---

## 2. 三个社区 blob 的二进制取证（决定性证据）

用 `readelf`/`nm`/`modinfo` + 自写 ELF `__versions` 解析器（REA 的 ELF 布局能力需 pwntools provider，技能禁止自动安装，故用本地等价工具）取证：

| blob | 来源 | vermagic | module_layout CRC | 直连 insmod |
|---|---|---|---|---|
| `extra/dovi.ko` | OEM odm.img | `5.4.61-android11` | `3d77012b` ≠ 内核 `19e145ad` | ❌ |
| `kernel/vendors/dovi.ko` | CoreELEC CE-NG | `4.9.y` | `88989675` ≠ `19e145ad` | ❌ |
| `backup/dovi/dovi_tencent_a4pro.ko` | **用户自有 4Pro 固件** | `5.4.210` | 无 `__versions` 段 | ❌（vermagic 仍不符） |

**三个全部无法在本内核直接加载**——vermagic 与 CRC 双重不符。唯一可行路径是 `dv5-patch-dovi.py`：改 vermagic → 4.9.269、符号重命名走 shim、清零 `__versions` 绕过 CRC。

### patcher identity 校验（谁能当输入）

| blob | patcher check | 原因 |
|---|---|---|
| `dovi_tencent_a4pro.ko` | ✅ `STATUS=unpatched` | 导入 `get_cpu_type_from_media`，strtab 含 `unregister_dv_functions` |
| `kernel/vendors/dovi.ko` | ❌ `STATUS=invalid` | 缺 `get_cpu_type_from_media` |
| `extra/dovi.ko` | ❌ `STATUS=invalid` | 缺 `get_cpu_type_from_media` |

→ **唯一合法 patch 输入是用户自有 4Pro 的 5.4.210 blob**。

---

## 3. 修复 patcher 的 4 个真实 bug

原 `dv5-patch-dovi.py` 对唯一合格 blob 实际 patch **必然失败**。逐个定位并修复：

| # | bug | 现象 | 修复 |
|---|---|---|---|
| 1 | `patch_modinfo_kv` 槽位写死 | `new depends too long (22 > 8)`：blob 的 `depends=` 槽仅 8B，写不下 `dv_compat_shim` | 新增 `modinfo_entries`/`repack_modinfo`，整段紧凑重排（description 有 38B slack），段大小不变 |
| 2 | `patch_module_name` 槽位算短 | `new module name longer than slot (5 > 4)`：`dovi`→`dovi5` 正则只算出 4B | `module_name()` 把名称后连续 NUL 填充计入槽位（实测 +0x18 后有 4B NUL） |
| 3 | 符号重命名 suffix-share 假设 | `old symbol names survive: register_dv_functions`：原代码假设 register 是 unregister 子串，改一处连带两处；本 blob 两者是独立字符串（0x188a72 / 0x188a88） | 从 `.symtab` 的 st_name 精确收集每个符号的绝对偏移，逐个精确重命名，不靠子串假设 |
| 4 | 多处同名即拒绝 | `multiple register_dv_functions`：一个独立串 + 一个 unregister 子串 | 改为按 symtab 引用消歧，只重命名被引用的独立串 |

备份：`dv5-patch-dovi.py.bak-4pro-fix`（package.mk 只 cp 明确文件名，不会被打包）。

### 修复后 patch 产物验证

```
vermagic:   4.9.269 SMP preempt mod_unload modversions aarch64   ✅ 匹配内核
depends:    dv_compat_shim                                        ✅
name:       dovi5                                                 ✅
未定义符号: get_cpu_type_from_media, register_dv5shim_func,
            unregister_dv5shim_func  (shim 提供)
            get_meson_cpu_version    (vmlinux 提供)
            其余 printk/memcpy/...   (内核基础符号)
__versions: 清零（绕过 module_layout CRC）                        ✅
check:      STATUS=patched                                        ✅
link check: 7 shim + 12987 kernel 符号全部解析                     ✅
SHA256:     04312a8e...（patch 后）
```

补丁脚本把 `dovi5.ko` 从"5.4.210 不可加载"变成"4.9.269 可加载"，且所有依赖符号在目标内核可解析。

---

## 4. 实施：内置 blob + 自动 patch（开箱即用）

1. **把 dovi5-prepare 加入构建**：`options` 的 `ADDITIONAL_PACKAGES` 追加 `dovi5-prepare`（此前该包从未被编译，dovi-loader 的 dovi5 分支永远空转）。
2. **内置 blob**：`dovi_tencent_a4pro.ko`（用户自有 4Pro 原厂 blob，SHA256 `f961cfac...`，1.6M）复制为包资源 `blob/dovi5-blob.ko`，安装到只读 `/usr/share/dovi5/dovi5-blob.ko`。
3. **SEARCH 兜底**：`dovi5-prepare` 的 blob 搜索路径末尾追加内置路径，用户 `/storage/.config` / `/flash` / `/storage` 的 blob 仍优先（可覆盖）。
4. **只读安全**：脚本 SEARCH 源只读、写到 `/storage/.dovi5/`，从不修改源；符号链接/hardlink 防护保留，内置 blob 不会被误删。
5. **加载链路**：`dovi-loader start` → `modprobe dv_compat_shim` → `load_dovi_ng` → insmod `/storage/.dovi5/dovi5.ko`（带 stamp+SHA256 校验）。

**效果**：无需用户手动放 blob，开机自动 patch 并加载，DV 开箱可用；用户仍可用自己的 blob 覆盖。

### 构建产物验证（已通过）

```
install_pkg/dovi5-prepare-0/usr/share/dovi5/dovi5-blob.ko   ✅ 内置 blob 进包
install_pkg/dovi5-prepare-0/usr/lib/coreelec/dv5-patch-dovi.py ✅ 修复版 patcher
install_pkg/dovi5-prepare-0/usr/lib/systemd/system/dovi5-*.service ✅ 开机服务
产物 patcher 含 repack_modinfo / symtab-ref / NUL-padding 三处修复标记    ✅
产物 blob SHA256 = f961cfac... 与源一致                        ✅
.bak 备份未被打包（package.mk 只 cp 明确文件名）                ✅
make release EXIT=0，真实错误 0（libgpg-error 为包名噪声）      ✅
```

---

## 5. 诚实边界

- **实机 insmod 未验证**：沙箱无 4.9.269 目标内核运行环境，加载成功基于 vermagic/CRC/符号三重静态证据 + CoreELEC 社区成熟机制，最终需目标机 `dmesg | grep -i dovi` 确认。
- **DV 功能完整性**：blob 提供 DV 注册能力，但 FEL/VS10 完整转换仍依赖内核 amdolby_vision 节点与 Kodi 配置（上一轮已处理 VS10 决策引擎）。
- **REA ELF 布局能力**未启用（需 pwntools，技能禁止自动安装），本次用本地 readelf/nm 等价取证，证据可回查。
