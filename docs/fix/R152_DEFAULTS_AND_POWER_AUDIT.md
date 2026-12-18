# R152 默认配置失效 / 开机-关机链路专项诊断与修复报告

日期：2026-12-18
范围：Aurora4Pro / CoreELEC 21 (Amlogic-ce, `projects/Amlogic-ce/devices/Amlogic-ng` + `projects/Amlogic-ce/packages/mediacenter/kodi`)
约束：Kodi 原生内置，不引入 APK / 插件；低风险、OTA / 刷机生效；无模态弹窗。

## 1. 结论摘要

本轮用户反馈的「刷机默认还是英文、按键音没关、默认操作不生效」不是单一脚本漏跑，而是**配置格式与 Kodi 21 解析器不匹配**叠加首次启动时序问题。共确认 4 个主根因、1 个非法默认值，以及 2 组关机顺序缺陷：

1. **核心根因：`guisettings.xml` 写了 Kodi 21 读不到的格式。** 旧模板和旧自愈脚本把设置写在 `<locale>/<services>/<audiooutput>/...` 分组里，并带 `id="完整ID" value="..."` 属性。Kodi 21 `CSettingsManager::LoadSetting()` 的 v1 路径按 `category.setting` 找 `<category>` 下的 `<setting子标签>`，v2 路径只找根的直接子 `<setting id="完整ID">文本</setting>`；旧格式两条路径都匹配不到，所有这类设置被**静默忽略**，系统回落 Kodi 默认（英文、按键音开、8080 关、透传关），但 `<general>/<resolutions>/<viewstates>` 齐全，`CSettings::Load` 不报错，因此日志看似“加载成功”。这解释了为什么此前多轮修补语言仍不生效。
2. **蓝光区码默认值非法。** Kodi 21 `settings.xml` 中 `bluray.playerregion` 合法选项只有 `1(A)/2(B)/4(C)`，旧默认写 `3` 会让 `FromString` 失败并回落 A 区；现改为 `4`，并自动纠正存量文件中的非法 `3`。
3. **首次启动时序竞争 + 一次性 marker 被提前烧掉。** `skin-selfheal.service` 在 `kodi-config` 之前运行；全新 `/storage` 尚无 `guisettings.xml` 时旧 `cn-defaults-heal.py` 直接写迁移 marker 并返回，随后 `kodi-config` 才复制模板，但自愈不再重跑。另 `skin-selfheal.service` 原先与 `kodi-data-ram-setup.service` 无顺序关系，RAM 盘模式下会与 bind-mount 竞争。
4. **R90 开机优化改错了包路径，实际构建从未使用。** 构建系统对 `projects/Amlogic-ce/packages/mediacenter/kodi/` 项目级包优先于通用 `packages/mediacenter/kodi/`。R90 只改了通用副本，项目级 `kodi.service` / `kodi-autostart.service` 仍 `After=network-online.target graphical.target`，`waitonnetwork` 也缺 `WAIT_NETWORK_TIME=3` 兜底。
5. **关机同步顺序缺陷（RAM 盘 / tmpfs 日志模式）。** `kodi-data-ram-setup.service` 和 `kodi-tmpfs-log-setup.service` 使用 `DefaultDependencies=no`，但没有 `Conflicts=shutdown.target` / `Before=shutdown.target`，关机时 `ExecStop`（把 RAM 中 userdata/Database 或日志同步回持久层）不保证执行，存在丢数据/丢日志风险。

已按上述根因完成代码修复、回归测试和文档更新；本轮未修改 C/C++ 内核/播放核心路径。设备当前不可操作，真机验收项见 §6。

## 2. Kodi 21 源码证据

审计树：`/home/user/audit-kodi/kodi-r148`（Kodi 21.3 基线）

- `xbmc/settings/lib/SettingsManager.cpp:1071-1122` `CSettingsManager::LoadSetting()`：
  - `ParseSettingIdentifier(settingId, categoryTag, settingTag)` 后先尝试 `node->FirstChild(categoryTag)->FirstChildElement(settingTag)`（v1）；
  - v1 未命中时只在 `node->FirstChildElement("setting")` 的直接子节点里按 `Attribute("id") == settingId` 查找（v2）；
  - 值读取使用 `settingElement->FirstChild()->ValueStr()`：**只认标签文本内容**，不读 `value="..."` 属性；
  - 带 `default="true"` 属性时执行 `setting->Reset()`。
- `xbmc/settings/DisplaySettings.cpp:435-449`：缺少 `<resolutions>` 直接 `return false`，会导致整个 `CSettings::Load` 失败重置全部配置。
- `xbmc/view/ViewStateSettings.cpp:75-80`：缺少 `<viewstates>` 直接 `return false`。
- `system/settings/settings.xml`：
  - `locale.language` 为 `type="addon"`，合法值必须是语言 addon ID `resource.language.zh_cn`（不是 `zh_CN`）；
  - `bluray.playerregion` options 仅 `1/2/4`；
  - `audiooutput.guisoundmode` 默认 `1`，`0` 才是关闭 GUI 按键音；
  - `audiooutput.guisoundvolume` 默认 `100`，`0` 双保险静音；
  - `filecache.buffermode` 默认 `4`（Kodi 原生远程缓存）。

## 3. 修复明细

### 3.1 新增统一 v2 读写/归一化模块

`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/guisettings_v2.py`（新增）

- `parse_file/parse_text`：保留注释解析；
- `normalize_root`：
  - 把所有嵌套 `<setting>` 迁移为根直接子节点；
  - 清理已空的分组容器（保留 Kodi 子设置节点 `general`、`resolutions`、`viewstates`）；
  - 把 `value="..."` 属性转换为文本内容；
  - 去重（优先非 `default` 值）；
  - 末尾 `validate_root` 校验无嵌套、无重复、无缺 `id`；
- `set_setting`：写根直接子 `<setting id="...">值</setting>`，清除本次写入项的 `default` 属性，支持 `only_if_default`；
- `serialize/save_settings`：写前重新解析自检；临时文件 + `fsync` + `os.replace` 原子写入 + 可选 `.bak` 备份 + 目录 `fsync`，并保留原权限；失败清理临时文件。

### 3.2 默认 `guisettings.xml` 模板改为 Kodi 21 v2 扁平格式

`projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml`

- `<settings version="2">` 下 24 个**根直接子** `<setting id="...">文本值</setting>`，无分组包裹、无 `value` 属性；
- 默认值：`locale.language=resource.language.zh_cn`、`locale.use24hourclock=true`、`audiooutput.guisoundmode=0`、`audiooutput.guisoundvolume=0`、`bluray.playerregion=4`、`lookandfeel.font=Default`、`lookandfeel.skin=skin.bluray`、`filecache.buffermode=4`、8080 web 默认开启 + 认证 + `kodi/kodi`、未知来源开启、音频默认设备与透传默认保持；
- 保留历史约定 `audiooutput.channels=2`（R33 冒烟契约，见 §7 注意事项）；
- 经 `xml_merge.py` 与包级 `config/guisettings.xml` 合并后输出仍为 24 个直接 `<setting>`，无嵌套、无 `value` 属性，且含 `<resolutions/>` / `<viewstates/>` / `<general><settinglevel>2</settinglevel></general>`。

### 3.3 重写两个开机自愈脚本

- `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/cn-defaults-heal.py`
  - 复用 `guisettings_v2` 归一化并原子写回；
  - `DESIRED_R64.bluray.playerregion` 改为 `"4"`；存量非法区码（不在 `1/2/4`）始终纠正为 `4`，即使用户已过首次迁移；
  - `main()` 开头 `_has_any_target()`：没有任何目标 `guisettings.xml` 时直接返回 0，**不写 R143/R151 marker**，避免首次启动被 `skin-selfheal` 提前烧掉一次性迁移；
  - 保留 R143 首次强制收敛、后续 `default-only` 自愈；保留 R151 `filecache.buffermode` 一次性迁回 4 逻辑。
- `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/webserver-selfheal.py`
  - 复用 `guisettings_v2` 归一化、v2 扁平写回、原子保存与 `.webserver-selfheal.bak`；
  - 无目标文件时直接返回 0，不提前 `read_aud_cap()` 重试 2s；
  - 保留 8080 默认开启 + `kodi/kodi`、旧免密迁移、用户非空自定义密码及手动关闭保留、XML 转义保留；
  - 保留按 HDMI `aud_cap` 自动切换音频透传逻辑。

### 3.4 启动配置脚本 `kodi-config` 增加最后一道自愈

`projects/Amlogic-ce/packages/mediacenter/kodi/scripts/kodi-config`

- 语言兜底注入改为根直接子 v2 文本格式 `<setting id="locale.language">resource.language.zh_cn</setting>`；
- `<resolutions>` / `<viewstates>` 缺失检测支持空元素写法 `<resolutions/>` / `<viewstates />`，避免误判重复插入；
- 在模板复制、结构补齐、皮肤纠偏之后，调用 `cn-defaults-heal.py` 与 `webserver-selfheal.py`（失败不阻断 Kodi 启动），保证首次刷机/OTA/Kodi 重启都会收敛，不依赖 `skin-selfheal.service` 与 `kodi.service` 的跨 target 顺序。

### 3.5 项目级开机与关机系统单元

权威路径 `projects/Amlogic-ce/packages/mediacenter/kodi/system.d/`：

- `kodi.service`：`After=graphical.target`（移除 `network-online.target` 顺序阻塞），保留 `Requires=graphical.target`、`Wants=network-online.target`；
- `kodi-autostart.service`：`After=graphical.target`（移除 `network-online.target`）；
- `kodi-waitonnetwork.service`：补 `Environment=WAIT_NETWORK_TIME=3` 兜底，配置文件存在时仍由 `EnvironmentFile` 覆盖。

关机和 RAM/日志同步顺序：

- `skin-selfheal.service`：补 `Conflicts=shutdown.target`、`Before=kodi.service shutdown.target`、`RequiresMountsFor=/storage`，`After=local-fs.target kodi-data-ram-setup.service`；
- `packages/sysutils/kodi-data-ram/system.d/kodi-data-ram-setup.service`：补 `Conflicts=shutdown.target`、`Before=... shutdown.target`；
- `packages/sysutils/kodi-tmpfs-log/system.d/kodi-tmpfs-log-setup.service`：补 `Conflicts=shutdown.target`、`Before=... shutdown.target`。

### 3.6 测试与门禁

- `scripts/smoke-test-dune`：旧模板断言由 `value="..."` 改为 v2 文本式；继承测试补 `sys.path` 以导入同目录 `guisettings_v2.py`；新增"无目标不烧 marker"、旧分组归一化、非法区码 3 纠正、合法 2 保留、v2 扁平输出、镜像 `xml_merge` 产物、`kodi-config` 接入、项目级开机单元、关机顺序、`lint-scope` 登记等回归断言；
- `scripts/lint-scope.txt`：登记 `guisettings_v2.py`。

## 4. 关机 / 待机 / 重启 / 开机链路审计结论

### 4.1 开机

- `kodi.service` / `kodi-autostart.service` 项目级权威路径已修正网络顺序依赖；`kodi.target` 仍保留 `Requires/After=network-online.target`（上游行为），但 `kodi.service` 不再 `After` 它，桌面首帧不被网络等待阻塞；`kodi.target` 的 active 状态仍受网络等待影响，属预期，可在后续单独评估。
- `kodi-config` 作为 `ExecStartPre=-` 最后兜底，现已串起模板 v2 格式 + 默认值 + 皮肤 + 8080/音频策略；`skin-selfheal.service` 仍并行/pre-Kodi 运行，形成双保险。
- `skin-selfheal.service` 与 `kodi-data-ram-setup.service` 已建立顺序，避免 RAM 盘模式下改到挂载前旧文件。

### 4.2 关机 / 重启

- `kodi-halt.service` / `kodi-poweroff.service` / `kodi-reboot.service` 通过 `Before=systemd-{halt,poweroff,reboot}.service` + `After=kodi.service` + `/usr/lib/kodi/kodi-after` + 可选 `/storage/.config/shutdown.sh <action>` 钩子工作；默认无 `shutdown.sh` 属上游设计，未发现确定性源码缺陷。
- `kodi-data-ram-setup.service` 的 `ExecStop=/usr/lib/coreelec/kodi-data-ram-down.sh` 现已显式排在 `shutdown.target` 前，并保持 `Before=kodi.service`（停机逆序：Kodi 停止 → tmpfs-log 落盘 → data-ram 同步 → shutdown），降低 RAM 盘模式下 userdata/Database 丢写风险（`kodi-data-ram` 默认 `KDR_ENABLE="0"`，仅启用时生效）。
- `kodi-tmpfs-log-setup.service` 的 `ExecStop` 同样获得停机保证，tmpfs 日志会先落盘。

### 4.3 待机 / 休眠

- 内核配置 `projects/Amlogic-ce/devices/Amlogic-ng/linux/linux.aarch64.conf`：`CONFIG_SUSPEND=y`、`CONFIG_SUSPEND_FREEZER=y`、未关闭 `SUSPEND_SKIP_SYNC`、未启用 `HIBERNATION`，属正常可挂起配置；
- `scripts/install` 将 `sleep.d/*` 安装到 `/usr/lib/systemd/system-sleep`，`sleep.d.serial/*` 安装到 `/usr/lib/systemd/system-sleep.serial`；`openelec-sleep.sh` 负责执行 serial hooks；
- `wifi.power` 在 resume 后执行 `connmanctl disable wifi; sleep 5; connmanctl enable wifi`，5s 为上游既定重连延迟，本次未改动，列入真机待确认项；
- `/etc/profile` 通过 `98-busybox.conf` 导出 `HOME=/storage`，sleep hooks 的 `$HOME` 路径正确；
- 未发现源码级待机阻塞缺陷，待机和恢复表现需真机验证。

## 5. 验证结果（本轮实际执行）

| 检查项 | 结果 | 说明 |
|---|---|---|
| `scripts/smoke-test-dune` | PASS=250 FAIL=0 SKIP=112 | 新增 R152 回归项通过；112 条镜像级断言因当前无 build 产物 SKIP |
| `scripts/lint.sh -v`（宿主默认 PATH） | FAIL=0 SKIP=1 | Python（py_compile/pyflakes/flake8/pylint/black/mypy）、Shell、C、ASan+UBSan、kdk 全部通过；宿主默认 PATH 无交叉编译器导致 lint 内交叉 ASan 记 SKIP |
| `scripts/ci-local.sh`（带交叉 PATH） | FAIL=0 SKIP=4 | lint / aipq-bench / skin-audit / asan-aarch64 / smoke 全部 PASS；fastvfs/emby 步骤因脚本默认环境缺新版 curl 与 patched Kodi 源码树记 SKIP，已手动补环境执行 |
| `tools/fastvfs-harness/build_and_run.sh` | PASS=36 FAIL=0 | 使用 `/tmp/curl86` 静态 curl 8.6 执行 |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=26 FAIL=0 | 使用 `/tmp/curl86` 静态 curl 8.6 执行 |
| `tools/emby-r146/run_tests.sh` | PASS=54 FAIL=0 | `EMBY_SRC_DIR=kodi-r148` + rapidjson 头文件执行 |
| `systemd-analyze verify`（6 个修改单元） | 无语法告警 | 仅按预期提示宿主缺少 `/usr/lib/kodi/...`、`/usr/lib/coreelec/...` 等目标机路径 |
| `sh -n` / `shellcheck -S warning`（`kodi-config`） | 通过 | 无告警 |
| `xml_merge.py` 合并模板验证 | 通过 | 24 个直接 `<setting>`、无嵌套、无 `value` 属性，值全部与预期一致；对照 Kodi `settings.xml` 全部 ID/选项合法 |
| `git diff --check` | 通过 | 无空白错误 |

## 6. 真机验收清单（设备恢复可操作后）

1. **全新刷机**：首次开机进入简体中文界面；按键音关闭；时间 24 小时制；蓝光 C 区；设置级别 Advanced。
2. `cat /storage/.kodi/userdata/guisettings.xml`：确认 `<settings version="2">` 下直接子 `<setting id="locale.language">resource.language.zh_cn</setting>`、`<setting id="audiooutput.guisoundmode">0</setting>` 等，**没有** `<locale><setting ...>` 分组格式。
3. `grep -i 'language\|resource.language' /storage/.kodi/userdata/kodi.log`（或 `/storage/.kodi/temp/kodi.log`）：确认加载 `resource.language.zh_cn` 而不是 `en_gb`；`grep -i 'unable to read value of setting' kodi.log` 应为空。
4. 检查 `/storage/.kodi/temp/skin-selfheal.log` 有 `cn-defaults-heal.py completed`、`webserver-selfheal.py completed`；检查 `/storage/.config/.cn-defaults-r143-selfheal-v2`、`.cn-defaults-r151-cache-default` 已生成且非空目标下才生成。
5. OTA 保留 `/storage` 旧配置：确认旧英文/按键音被迁移，手动改回英文或开启按键音、手动改 `buffermode=3`、手动选 A/B 区后重启不会被覆盖；旧 `playerregion=3` 会被纠正为 4。
6. 8080：浏览器访问 `http://<盒子IP>:8080`，用 `kodi/kodi` 登录成功；修改密码后重启保留新密码。
7. **关机**：启用 `kodi-data-ram` 时关机后重新挂载检查 `/storage/.kodi/userdata` 与数据库更新时间/内容；`journalctl -b -u kodi-data-ram-setup -u kodi-tmpfs-log-setup` 应看到 stop 脚本执行、无超时。
8. **重启/待机**：多次重启无进不了桌面/皮肤失败；待机唤醒后 WiFi 约 5s 恢复、音频无 `snd_pcm_writei -77`；记录 `systemd-analyze blame` / `critical-chain` 与 `journalctl -b -u kodi -u skin-selfheal -u kodi-waitonnetwork` 用于回归对比。

## 7. 已知边界与建议后续

- **本轮无镜像产物**：未编译 `kodi.bin` 镜像，`smoke-test-dune` 中 112 条镜像级断言为 SKIP；需在 CI 完整构建后跑一遍 `smoke-test-dune`（重点看 R147 镜像级 Emby 门禁）。
- **设备当前不可操作**：以上验证为源码/静态/宿主 harness 级；真机行为（中文实际加载、关机同步、待机恢复）必须按 §6 复核。
- **`audiooutput.channels=2` 历史契约**：模板按 R33 冒烟要求保留 `2`（Kodi 21 枚举 `2` 表示 2.1；默认值为 `1`=2.0），而 `webserver-selfheal.py` 在 PCM-only sink 下写 `1`。建议 WB/真机确认非 PCM-only 场景声道布局是否符合预期，后续如要改口径需同步更新 R33 冒烟断言。
- **`kodi.target` 仍 `Requires/After=network-online.target`**：当前只解除了 `kodi.service`/`kodi-autostart.service` 的阻塞；系统整体 `kodi.target` active 仍会等网络等待（最长 3s 兜底/配置值），若需进一步压缩开机时间可后续单独审计。
- **`wifi.power` resume 5s 延迟**：上游既定逻辑，未改动，待真机确认是否可缩短。
- **`kodi-data-ram` 默认关闭**：`KDR_ENABLE="0"`，本轮关机顺序修复只对启用的用户生效；开启前建议真机验证同步流程。
- **8080 默认凭据 `kodi/kodi`**：按 2026-12-18 用户明确授权恢复；仅建议作为初始凭据，提醒用户首次使用后修改密码并注意局域网暴露面。
- 其他 `DefaultDependencies=no` 的诊断类单元（如 `boot-trace.service`）未逐一补 shutdown conflict，当前不影响功能，如需进一步统一可后续处理。