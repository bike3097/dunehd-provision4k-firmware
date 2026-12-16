# R130 boot-trace 收尾记录丢失修复（/flash 只读竞态）

## 现象
- `/flash/boot-trace/boot-31.log` 只有 14 行，停在 `up=11.77 kodi_alive=1`，缺少 `MILESTONE M3`、`DESKTOP REACHED`、`MILESTONE_SUMMARY`；但 journal 显示 `boot-trace.service: Deactivated successfully` 发生在 22:07:56，距 M2 22:07:43 约 13 秒，正好等于脚本 5 次稳定命中后正常 `exit 0` 的时间。说明脚本并没有提前死掉，而是收尾记录没写进文件。

## 根因
- 真机当前 `mount`：`/dev/sda1 on /flash type vfat (ro,...,errors=remount-ro)`。
- boot-trace 只在启动时 `mount -o remount,rw /flash` 一次；循环内所有写入都是 `>> "$BOOTLOG" 2>/dev/null`，一旦 /flash 在运行中被切回只读，后续写入返回 EROFS 且被 `2>/dev/null` 静默吞掉。boot-31 中 11.77s 后 /flash 变 ro（journal 不记录 mount remount 调用，无法确认具体触发者；仓库内 `dtb-autoupdate.service` 更新 dtb 及 `dtb-xml` 都会 remount,ro，外部部署流程也可能），于是后续 4 行 alive、M3、SUMMARY 全部丢失，但脚本仍按 5 次命中正常退出。

## 修复
`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/boot-trace.sh`
- 新增 `flash_is_ro()` / `ensure_flash_rw()` / `restore_flash_ro()`：
  - 启动后记录初始是否为 ro；
  - 启动头信息写入前、主循环每轮开头、崩溃/退出取证写入前、M3 收尾块写入前都检查并 `mount -o remount,rw /flash`，保证任何服务中途把 /flash 切 ro 都不会丢日志；
  - 收尾 `sync` 后若初始为 ro，则恢复 `mount -o remount,ro /flash`，不长期改变系统挂载状态。
- 保留原有 5 次稳定命中、写一次收尾即 `exit 0`、`Restart=no` 行为，不增加进桌面后的周期性写盘。

`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/systemd/system/boot-trace.service`
- `After=local-fs.target dtb-autoupdate.service`：若 dtb-autoupdate 需要更新 dtb（其结尾会 remount,ro），先让它完成，减少启动阶段抢 /flash 挂载状态。

`scripts/smoke-test-dune`
- 新增 R130 两条源码级判据：服务排在 dtb-autoupdate 之后；脚本含写前 ensure rw 与收尾恢复 ro。

## 验证
- [x] `sh -n boot-trace.sh`
- [x] `bash scripts/lint.sh`：FAIL=0（errors=0 warnings=0）
- [x] `bash scripts/smoke-test-dune`：PASS=231 FAIL=0 SKIP=104
- [x] git commit & push origin coreelec-21-cpm
- [ ] 用户 WorkBuddy 增量编译后重启，实机确认最新 `/flash/boot-trace/boot-32.log` 末尾包含 `MILESTONE M3`、`DESKTOP REACHED`、`MILESTONE_SUMMARY`，且 `/flash` 最终回到 ro。

## 附：system_a-cow 说明
- `system_a-cow` 不是文件系统，`android-super.py list` 的 `unknown` 只是按 ext4 魔数探测失败，不代表损坏。
- 它是 Android 11 虚拟 A/B（Virtual A/B）OTA 的 COW（copy-on-write）快照/暂存块设备，供 Android `dm-snapshot` 做更新期间写时复制；本身没有文件系统。
- CoreELEC 不启动 Android，不建立 dm 设备，也不挂载 super 内任何逻辑分区，所以显示“未激活”是正常状态，不是故障。它只占 super 内 536.8 MiB 固定空间，不影响 USB 上的 `/storage`（27.6 GiB 可用）。不要手动删除或修改 super 元数据。
