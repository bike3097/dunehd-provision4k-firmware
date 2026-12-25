# R250：移除自定义「剧库」入口并核查 SSH 偶发重连失败

- 日期：2026-12-25
- 版本：固件 `1.0.1R1beta97`（并入未构建 beta97，版本号不变）；皮肤 `2.0.0~rc174`；`script.dune-control 1.0.17`
- 背景：beta94 实测反馈「不需要剧库入口，原版剧库插件可直接用」；另反馈当天 SSH 突然连不上、重连失败，过一会自行恢复。

## 一、移除自定义剧库入口

按实测反馈，不再由固件或皮肤提供剧库快捷入口，原版 `plugin.video.juku` 按插件默认方式独立安装使用即可。

1. `packages/mediacenter/kodi-theme-bluray/files/1080p/Home.xml` 恢复 R242 之前版本：
   - 底部 7 个槽位每个恢复为 9 个候选（movies/tvshows/music/pictures/network/settings/favorites/video/tv），`HomeNavButton` 70→63。
   - 删除 1164–1170 七个「剧库」按钮及 7 个 `HomeFocusTile` 的 1164–1170 焦点条件。
   - 影片/连续剧按钮固定执行 `videodb://movies/titles/`、`videodb://tvshows/titles/`，不再读取 `emby.enabled` 或 `plugin.video.juku` 切换入口。
2. `SkinSettings.xml` 恢复 7 槽循环为原 10 项（收藏→留空→默认），`Variables.xml` 删除 7 处 juku 名称分支；皮肤双语字符串删除 `#31874`。
3. `Includes.xml` 的 `HomeNavButton` 删除只服务于剧库切换的 `act3/cond3` 参数与 onclick；保留 R249 的 `AnimWindowSlide` `out` 参数。
4. `script.dune-control 1.0.17`：`SLOT_OPTIONS` 删除 `("juku", 30651)`，槽位选择器恢复 10 项；删除双语字符串 `#30651`；`addon.xml`/`package.mk` 升 1.0.17，changelog 记录移除项。
5. 保留：Emby 总开关（设置首项、`emby.enabled`、回写禁用标记）、Kodi 补丁 102/119（插件条目点击回退 `OnSelect`）、`MyVideoNav` 海报 `aspectratio=keep`、R249 的返回 `out=0`。旧设备若仍保存 `home.slotN=juku`，因不在候选排除列表而按该槽默认项显示，不会空槽；在槽位选择器重新选择即写回合法 10 项之一。

## 二、SSH 偶发重连失败核查

数据源：beta96 日志包 `dune-logs-v6.4-20261225_212949.tar.gz` 中 `journalctl.txt` 与 `dune-selftest-v6.4-20261225_212949.txt`。

| 时间（12-25） | 证据 |
| --- | --- |
| 01:26:09 | `sshd[3995]: Server listening on 0.0.0.0 port 22.` 与 `Server listening on :: port 22.`，之后无 sshd 重启 |
| 21:21:16 | `sshd-session[4887]: Accepted password for root from 192.168.1.9 port 32722 ssh2` |
| 21:28:49 | 内核 `rcu_sched detected stalls on CPUs/tasks: 1-...` |
| 21:29:15 | 内核 `NMI watchdog: BUG: soft lockup - CPU#1 stuck for 22s! [swapper/1:0]`，`PC is at __do_softirq+0xc0/0x41c` |
| 21:29:18 | 内核 `vfm_map_store` 解码器复位；同刻 `sshd-session[4889]: Read error from remote host 192.168.1.9 port 32722: Connection reset by peer` |
| 21:29:42 | `sshd-session[5356]: Accepted password for root from 192.168.1.9 port 27417 ssh2`，SSH 恢复 |

- 自检 `[PASS] SSH 22 端口 :: 监听中`；全日志无 `sshd` 崩溃、无 Failed password、无端口/配置变更、无 `wlan0` deauth/disassoc。
- 结论：SSH 服务本身正常；失联窗口与 `CPU#1 soft lockup`（`__do_softirq` 卡死 22s）、RCU stall、视频解码器 reset 完全重合，CPU/软中断锁死期间网络协议栈与 sshd 无法调度，重连超时；解码器复位后系统恢复，SSH 随即可重连。根因归入 R249 已记录的内核 CPU1 soft lockup/IRQ 问题，由 WB 在 linux-amlogic 内核/驱动侧排查，本轮未修改 sshd、端口或防火墙。

## 三、验证

- `python3 -B tools/dune-control-r242/test_emby_switch.py`：PASS（10 项槽位、Emby 开关保留、Home 63 按钮/无剧库引用、补丁 102/119 仍在）。
- `python3 -B tools/dune-r244/test_audit_today.py`：PASS（7 槽×9 候选真值表、none 不显示、无 1164–1170、Emby 开关不进入 Home）。
- `scripts/verify-skin-clean.py`：HomeNavButton 期望 63；皮肤审计、按钮契约与 kdk 严格检查见复测记录。
- 两轮 `scripts/lint.sh` 与 `scripts/smoke-test-dune` 见 `docs/fix/R250_checks_push_log.md`。
- 未能在本机验证：WB 构建皮肤 rc174 / dune-control 1.0.17 镜像及真机旧配置 `slot=juku` 回退、原版剧库插件独立启动；SSH 内核软锁需 WB 真机/内核侧继续定位。
