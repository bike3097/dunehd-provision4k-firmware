# 进桌面故障定位与修复报告

> 时间：2026-12-07 18:xx GMT+8
> 触发：用户刷机后进不了桌面，上传 boot-trace.zip（boot #1，5 次崩溃）
> 目标：能进桌面

## 现象与影响

从 boot-trace 读出的事实：

- 内核 4.9.269，机器 Tencent Aurora Box 4pro，固件版本 `21.3-Omega_avdvplus_R10_20261207144558`（上一版）
- Kodi 反复崩溃 5 次（`crashes=0 → 5`），最后 `boot_status=SAFE`
- 每次崩溃的 Kodi 日志固定报：`Failed to load skin 'skin.avdvplus.estuary'` → `Default skin 'skin.avdvplus.estuary' could not be loaded! Terminating..`
- 用户看到的就是卡在启动/安全模式，进不了桌面

## 已确认事实

1. 镜像里 `skin.dunehd v1.1.0 installed`，默认配置 `/usr/share/kodi/config/guisettings.xml` 里 `lookandfeel.skin=skin.dunehd`——镜像本身是对的。
2. Kodi 实际读到的却是 `skin.avdvplus.estuary`——这个皮肤包不在镜像里（已移除）。
3. `skin-selfheal.service` 已 enable，带 `Before=kodi.service`，但它 `WantedBy=multi-user.target`，而 Kodi 由 `kodi.target` 拉起，两个 target 并行，`Before` 不保证跨 target 顺序——自愈脚本没赶在 Kodi 前跑。
4. Kodi 的 `settings.xml`（`/usr/share/kodi/system/settings/settings.xml`）里 `lookandfeel.skin` 的 `<default>` 是上游遗留的 `skin.avdvplus.estuary`——用户配置缺失/失效时会回退到它。
5. 内核日志另有独立问题：`init_module+0x0/0xffc [dovi5]`、`Code: bad PC value`——insmod dovi5 时内核 Oops，是 5.4.210 blob 与 4.9 内核 ABI 不兼容，静态 CRC 对齐解决不了。此项非进不桌面的直接原因，但每次开机都 Oops，影响稳定。
6. 生效的是设备级源码 `projects/Amlogic-ce/packages/mediacenter/kodi/`，通用 `packages/mediacenter/kodi/` 是覆盖前的副本——第一轮改错文件导致白编两次。

## 已确认事实 / 未确认假设

- 已确认：坏皮肤 ID 来自用户 `/storage` 残留配置 + settings.xml default，两条路径都可能被 Kodi 读到。
- 未确认：具体是哪一条路径命中（boot-trace 没抓到 `/storage/.kodi/userdata/guisettings.xml` 内容）。本修复对两条路径都做了封堵，不依赖区分。

## 修复内容（4 处，均已进最终镜像）

| # | 文件（设备级生效） | 改动 | 作用 |
|---|--------------------|------|------|
| 1 | `projects/Amlogic-ce/.../kodi/scripts/kodi-config` | 在 `ExecStartPre` 里加皮肤强制纠正：读当前皮肤，若目录在镜像里不存在则改写为 `skin.dunehd` | 每次 Kodi 启动前必执行，堵住用户 `/storage` 坏值，是最后一道保险 |
| 2 | `projects/Amlogic-ce/.../kodi/package.mk` | 安装期把 `settings.xml` 的 `<default>` 从 `skin.avdvplus.estuary` 改为 `skin.dunehd` | 堵住配置缺失时的回退值 |
| 3 | `projects/Amlogic-ce/.../libreelec/skin-selfheal.sh` | 补标签式解析 + kodi-data-ram 持久化路径 | 自愈脚本覆盖更多残留位置 |
| 4 | `projects/Amlogic-ce/.../dovi5-prepare/{config,scripts}` | `ENABLE=no` 默认关闭，且 ENABLE=no 时清理 `/run/dovi5-path` 彻底熔断 | 消除每次开机的内核 Oops（DV 功能当前不可用，代价已说明） |

## 验证结果

构建：
- `make release` 330/330 完成，`make image` 完成，无错误
- 新包：`DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261207184248-Generic.img.gz`（263M）
- SHA256：`7cf1d9a11cb50a61c2cee5d9bd94d0490bd771c9c8351a6d2275ba575b635961`

从最终镜像（`build.DuneHD.../image/system`）核验：
- `kodi-config` 含强制皮肤纠正 ✅
- `settings.xml` default = `skin.dunehd` ✅
- `dovi5.conf` = `ENABLE=no` ✅
- `skin-selfheal.sh` 含 persist 路径 ✅
- `skin.dunehd` addon 存在 ✅
- 坏 ID `skin.avdvplus.estuary` 仅出现在注释中，无实际生效 👌

## 未覆盖范围

- **未做实机验证**：沙箱无 4pro 硬件，无法确认刷入后确实进桌面。需要用户刷入新包后回传新的 boot-trace。
- 内核 Oops 的 dovi5 采用"默认关闭"规避，未从根上修复 blob 与 4.9 内核的 ABI 不兼容（那需要重新编译一个真正的 4.9 内核 dovi 模块，或放弃该 blob）。DV 播放功能因此默认不可用，用户可在 `/storage/.config/dovi5.conf` 改 `ENABLE=yes` 自行承担 Oops 风险。

## 下一步

1. 刷入新包，确认进桌面。
2. 若仍失败，回传新的 boot-trace，重点看 Kodi 是否还报 `skin.avdvplus.estuary`。
