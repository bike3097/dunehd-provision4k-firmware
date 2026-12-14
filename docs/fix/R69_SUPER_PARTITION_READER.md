# R69 · NG 只读解析 Android super 分区（LP 动态分区）

日期：2026-12-14
范围：仅 Amlogic-ng。新增
`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py`。

## 一、目标

4 Pro 的 eMMC 上仍留着 Android 的 `super`（DTB 里 `0x64000000` = 1.6 GiB），里面是
dynamic partition 的 `system` / `vendor` / `product`。CoreELEC 没有 liblp，也没有
dm-linear 用户态工具，所以这块既读不到也用不上。本工具补上"只读"这一段：
解析元数据 → 列逻辑分区 → 用 loop 偏移只读挂载，或整段导出成 img。

## 二、格式依据（全部对 AOSP 源码，不靠记忆）

来源：`platform/system_core/fs_mgr/liblp`

| 项 | 值 |
|---|---|
| geometry 位置 | `LP_PARTITION_RESERVED_BYTES`=4096，备份 +4096 |
| geometry 结构 | magic `0x616c4467`，`struct_size` 52，checksum=结构体内 SHA256（校验字段置 0） |
| 主元数据 slot n | `4096 + 4096*2 + n*metadata_max_size`（= 12288 + n*max） |
| 备份元数据 slot n | 主元数据区之后再偏移 `slot_count*metadata_max_size` |
| header | magic `0x414C5030`，`header_size` 128 或 256，表从 `slot + header_size` 开始 |
| 表项 | partition 52B、extent 24B、group 48B、block_device 64B |
| extent | `num_sectors(u64), target_type(u32), target_data(u64), target_source(u32)` |
| extent 语义 | `target_data` 是 super 内**绝对**扇区，可直接当 loop 偏移 |
| 目标类型 | 0 = LINEAR，1 = ZERO |

## 三、能力与边界

| 场景 | 支持 | 说明 |
|---|---|---|
| 列元数据 / 列逻辑分区 | ✅ | 四个副本（主/备 × slot）全校验，打印每个分区的段数与文件系统 |
| 单段 ext4 只读挂载 | ✅ | `LOOP_SET_FD` + `LOOP_SET_STATUS64`（offset/sizelimit），`ro,noload` |
| 多段分区导出 | ✅ | `dump` 顺序拼接各 extent，得到完整 img |
| 多段直接挂载 | ❌ | 需 dm-linear；本内核 `dm-linear` 编在 `dm_mod` 里，但缺用户态 dm 工具，暂不做 |
| erofs / f2fs | ❌ | 内核只编了 ext4/squashfs（`CONFIG_EROFS_FS` 不存在）；遇到会提示"用 dump" |

内核侧前提（都已满足，无需改配置）：`CONFIG_BLK_DEV_LOOP=y`、`CONFIG_EXT4_FS=y`、
`/dev/loop-control` 由 devtmpfs 提供、cmdline 已有 `loop.max_part=4`。

## 四、用法（盒子上的 /storage）

```sh
python3 /usr/lib/libreelec/android-super.py list
python3 /usr/lib/libreelec/android-super.py mount system      # -> /storage/super/system
python3 /usr/lib/libreelec/android-super.py mount --all
python3 /usr/lib/libreelec/android-super.py dump vendor /storage/vendor.img
```

设备节点自动探测顺序：`$ANDROID_SUPER_DEVICE` → `/dev/super` → `/dev/block/super` →
`/sys/class/block/super` → `/proc/partitions` 里名为 `super` 的分区 →
`/dev/disk/by-partlabel/super` → `mmcblk0p15`。找不到时会报错，可用环境变量指定。

## 五、测试记录（VM 上跑，合成镜像）

用 AOSP 格式手工构造 `super`（2 slot × 主/备 = 4 份元数据，`system` 1 段 ext4、
`vendor` 2 段、`product` 1 段 512 KiB）：

| 用例 | 结果 |
|---|---|
| `info` | 4 份元数据全部通过 SHA256；`first_logical_sector=4096` |
| `list` | 三行：`system 4.0MiB ext4@1.0MiB`、`vendor 2.0MiB 2 段`、`product 0.5MiB unknown` |
| `dump product` | 524,288 B，与 1024 扇区吻合 |
| `dump vendor` | 2,097,152 B，两段正确拼接 |
| `mount`（VM 无 loop-control） | 输出 `SKIP ... 打不开 /dev/loop-control`，退出码 1，无 traceback |

真机上唯一没验证的是 loop 挂载本身——VM 里没有 `/dev/loop-control` 且无 root，
这一步要靠盒子上跑一次确认。

## 六、风险

- 全程只读：`mount -o ro,noload`、`dump` 只读不写；不动 eMMC 分区表，不改 `super` 内容。
- 若 `super` 已被 CoreELEC 安装流程擦掉，工具会报"geometry 校验失败"，不会误挂别的分区。
- 挂在 `/storage/super/*` 下，卸载即恢复，不影响 Kodi 与 `/storage` 容量统计。
