# R70 DTB 编译噪音关闭（R70_DTB_WARNING_QUIET）

对应版本：R70　日期：2026-12-14　范围：Amlogic-ng（实际只动一个独立编译脚本，不影响任何镜像）

## 一、诉求

> "dtb噪音关闭掉，不报错，关键要正常使用。"

三条硬约束，缺一不可：

1. 编译输出干净，不再刷几十条告警；
2. 不能为了变干净而掩盖真错误；
3. 产物必须还能正常启动、功能不变。

## 二、原始症状

R68 时用真编译链跑过一遍板级 DTS，`exit 0`、`Error 0 / FATAL 0`，但告警 96 条：

| 检查项 | 条数 | 性质 |
|---|---|---|
| `unit_address_vs_reg` | 72 | 风格 |
| `simple_bus_reg` | 20 | 风格 |
| `unit_address_format` | 1 | 风格 |
| `pci_bridge` | 1 | 风格 |
| 派生：`pci_device_reg` / `pci_device_bus_num` / `unit_address_format` | 3 | `Failed prerequisite 'pci_bridge'` |

96 条全部是"节点名与 reg 写法不符合 dtc 的偏好命名"，没有一条指向真实硬件描述错误。

## 三、根因：不是 DTS 脏，是独立编译脚本口径不同

内核自己的构建规则 `scripts/Makefile.lib:281-289` 里写着：

```make
# Disable noisy checks by default
ifeq ($(KBUILD_ENABLE_EXTRA_GCC_CHECKS),)
DTC_FLAGS += -Wno-unit_address_vs_reg \
	-Wno-simple_bus_reg \
	-Wno-unit_address_format \
	-Wno-pci_bridge \
	-Wno-pci_device_bus_num \
	-Wno-pci_device_reg
endif
```

也就是说：**`make dtbs` 编译同一份 DTS 时，这 6 项本来是关着的，一条告警都不会出。**
那 96 条只出现在 `scripts/compile_dtb.sh` 手工调 dtc 的路径上——它没带这套参数。

所以这不是"DTS 有问题需要修"，而是"两条编译路径口径不一致"。修口径即可，不需要动一个字节的 DTS。

## 四、为什么不改 DTS 去消告警

改节点名/补 reg 确实能让 dtc 闭嘴，但代价是改掉设备树里的节点命名，而节点名直接进入 sysfs 路径：

- `f5000000.pcieA` → 改名后驱动的 `of_find_node_by_name("pcieA")`、日志里的设备名、排障脚本和自检里按现名硬编码的匹配全部要跟着改；
- 板级 DTS 是从 `mesonsc2.dtsi` / `sc2_s905x4_ah212.dts` 一路继承下来的 Amlogic 全平台命名习惯，改一处就要连锁改上游，等于把社区基树 fork 掉；
- 收益为 0（本来就不影响功能），风险非 0（可能让某个驱动 probe 失败或让日志检索断掉）。

用户的原话是"关键要正常使用"，这条路线与诉求相反，因此不采用。

## 五、改动（已执行）

只改一个文件：`scripts/compile_dtb.sh`，第 3 步 dtc 调用前加一份与内核**逐字对齐**的静音清单：

```
DTC_WARN_QUIET="-W no-unit_address_vs_reg -W no-simple_bus_reg \
-W no-unit_address_format -W no-pci_bridge \
-W no-pci_device_bus_num -W no-pci_device_reg"
dtc -I dts -O dtb ${DTC_WARN_QUIET} -o ... -b 8 ...
```

6 项与 `Makefile.lib` 完全相同，不多不少。不是"新开豁免"，是把独立编译口径拉回和 `make dtbs` 一致。

**未改**：DTS 正文、`build-custom/slim/*-slim.sh`、`build.sh`。
后者曾考虑往内核 DTS Makefile 追加 `DTC_FLAGS`，核对 `Makefile.lib` 后确认内核已经默认关了这 6 项，再追加属于重复，已撤回。

## 六、验证（三条都过）

在同一份展开后的 `flat.dts` 上跑真 dtc（`DTC 1.4.5-gb1a60033`）：

| 验证项 | 结果 |
|---|---|
| 告警数 | **0** |
| 错误数 | **0** |
| 退出码 | **0** |
| 产物 sha256 | `9e10afad7947b9c2caae8743d7ee4b869bb432ab55aca924a3e91a42bda7b1fc` — 与**未加参数时逐字节相同** |
| 反向验证 | 故意把 `compatible = "amlogic, meson-sc2";` 改成 `compatible = ;`，仍报 `Error: ... syntax error` / `FATAL ERROR`，退出码 **1** |

三条结论：

1. **噪音真关了**（96 → 0）；
2. **真错误没被吃掉**（反向验证 exit 1）；
3. **功能必然一致**——二进制逐字节相同，不存在"某节点被改名导致驱动找不到"的可能。这一条不是推理，是 sha256 相等的字节级证据。

## 七、对日常使用的影响

零。这个脚本只在开发机跑 `./build.sh dtb` 做 DTS 独立校验时用；设备上跑的 DTB 来自构建产物，本轮没有重新出包，盒子不需要动。

## 八、遗留

- 站点分发的包仍是 beta19（自检 2.9），与仓库 `711404767f` 不一致；是否出 beta20 待定。
- 96 条告警的真实来源（Amlogic 基树命名习惯）本身不修——见第四节。