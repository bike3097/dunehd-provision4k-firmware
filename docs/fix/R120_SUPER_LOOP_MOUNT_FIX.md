# R120 真机 super 分区 features 崩溃修复

## 真机检查（SSH 192.168.1.13，1.0.1R1beta54，内核 4.9.269）

- [x] 设备节点 `/dev/super` 存在（179:28，对应 mmcblk0p28，1.8 GiB）。
- [x] `python3 /usr/lib/libreelec/android-super.py list` / `info` 正常：
  - geometry: offset=4096 max_size=65536 slots=3，slot0/1/2 主备元数据均有效；
  - active slot0（first-valid），first_logical_sector=2048；
  - 逻辑分区：`system_a` 1020.3 MiB / 10 extents / ext4、`vendor_a` 104.6 MiB / 5 extents / ext4、
    `product_a` 62.2 MiB / 1 extent / ext4、`odm_a` 7.2 MiB / 2 extents / ext4、
    `system_ext_a` 67.9 MiB / 3 extents / ext4、`system_a-cow` 536.8 MiB / 1 extent / unknown（非 ext4 COW）。
- [x] 原版 `python3 /usr/lib/libreelec/android-super.py features` 在真机崩溃：
  `BlockingIOError: [Errno 11] Resource temporarily unavailable`，位置 `mount_ro` 的
  `LOOP_SET_STATUS64`。dmesg 证据：`loop_set_status: loop4 () has still dirty pages (nrpages=1)`。
  原因是多段分区导出小镜像（odm_a 7.5MB）后立刻 LOOP_SET_FD + LOOP_SET_STATUS64 变更
  sizelimit，4.9 内核 loop_set_status 触发 invalidate_bdev 遇到脏页返回 EBUSY/EAGAIN；
  异常路径还泄漏了已绑定的 loop1-4、挂载点和 `.features-*.img` 临时文件。

## 修复内容（`android-super.py`）

- [x] 多段分区导出的临时 img 当 `lba_off=0` 且文件大小恰好等于 `sizelimit*512` 时，跳过
  `LOOP_SET_STATUS64`（LOOP_SET_FD 后 loop 默认容量就是整文件），彻底避开 4.9 内核脏页 EBUSY。
- [x] 仍需要设置 offset/sizelimit 时（如 `/dev/super` 直接挂单段 product_a），遇到
  EAGAIN/EBUSY 进行有界重试（`os.sync()` + 0.1s 退避，最多 6 次）。
- [x] `LOOP_SET_FD` 后配置失败时可靠 `LOOP_CLR_FD` 回收 loop 设备，不再泄漏；异常不再冒泡崩溃。
- [x] `dump_partition` 导出后 `flush + fsync`，确保镜像写回落盘再挂 loop。
- [x] 导入补齐 `errno`、`time`。

## 真机复测（修复版脚本上传到设备 /tmp 运行，未改动设备系统分区）

- [x] `python3 /tmp/android-super-test.py features`：`RC=0`，116 行正常输出。
- [x] 自动成功挂载扫描 5 个 ext4 分区：`system_a / vendor_a / product_a / odm_a / system_ext_a`；
  `system_a-cow` 因文件系统 unknown 正常 SKIP。
- [x] 提取结果：Android 11 / SDK 30 / patch 2021-03-05；props 8 文件 342 项；
  APK total=73 notable=0；init files=112 / sysfs=362 / setprops=35 / modules=11；
  KO files=53 loaded=52；权限 XML files=50 / features=42。
- [x] 能力对照：av1/dolby_audio/dolby_vision/dts/dualspdif/pppoe/sdr2hdr = present；
  hdr10_tmo = n/a（Android 5.4 模块 vermagic 不兼容）；aw/omx2/vulkan 等 = record。
- [x] 运行结束清理正常：`losetup -a` 只剩系统自身的 `/dev/loop0 (/flash/SYSTEM)`，
  `/storage/super` 为空，27.2 GiB 可用空间无临时大文件残留。

## 云端复测

- [x] `python3 -m py_compile` 通过
- [x] `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`
- [x] `bash scripts/smoke-test-dune`：`PASS=208 FAIL=0 SKIP=104`
