# R164 beta67 刷机后“死机/无法操作/无字体”根因诊断与修复

日期：2026-12-19
分支：`coreelec-21-cpm`
基线：`8b64ff4818`（R163 收口，beta67）
受影响版本：`1.0.1R1beta67`（**存在启动即不可操作/按键崩溃的致命二进制缺陷，建议立即停止分发并从站点撤下/替换**）
目标版本：`1.0.1R1beta68`（WB 重新 clean build 后发布）

---

## 一、结论先行

1. **“无法操作/死机”的首要根因不是向导、皮肤或 Rufus 写入错误，而是 beta67 的 `kodi.bin` 构建产物错误**：GCC 14.2.0 在 Kodi 启用 LTO 时发生 IPA-ICF 错折叠，把 `CPeripheral::~CPeripheral()` 与 `CPeripheral::PersistSettings(bool)` 合并到同一地址 `0xda44cc`，且析构函数无返回指令、形成自递归。用户按遥控/键盘 → `CPeripheralKeyboard::OnKeyPress` → `SetLastActive` → 虚调用 `PersistSettings` → 跳进析构自递归 → 8MB 栈耗尽 SIGSEGV。
2. **首次向导另有独立的焦点缺陷**：CoreELEC-settings 上游向导 XML 的 `button 1500/1501` 同时写了 `<visible>true</visible>` 与 `<visible>!String.IsEmpty(Control.GetLabel(1500))</visible>`；`wizard.onInit()` 在同一帧 `showButton()` 后立即 `setFocusId(1500)`，此时 label 尚未刷新被判不可见 → `Control 1500 in window 13001 has been asked to focus, but it can't`，界面无焦点，看起来也像“死机”。该 XML 属于 `service.coreelec.settings` 自带 Default 皮肤，**不是 `skin.bluray`**。
3. **冷启动 EDID 缺失导致无字体**：boot #3 时 HDMI `disp_cap` 为空 → `ProbeResolutions failed` → `Loaded 0 TTF font file(s)` 全界面无字；20:39 热插拔后 EDID 恢复，但已启动的 Kodi 不会自动重建字体，必须重启 Kodi 才恢复 12 TTF。
4. **崩溃处理把“崩溃”放大成“死机”**：`kodi.sh` 的 `print_crash_report()` 无超时运行 `gdb -batch -ex "thread apply all bt"`；对损坏递归栈的 core，gdb 会 100% CPU 卡死（真机实测 PID 7302 运行 16+ 分钟），`kodi.sh` 永不退出，systemd 仍显示服务 active，既不重启也无 UI，只能拔插电源。设备上 busybox 没有 `timeout` 命令。
5. **boot-trace 拖住关机/反复写 /flash**：`boot-trace.service` 缺少 shutdown 约束，`boot-trace.sh` 每 3s `remount,rw + sync` 且 Kodi 不存活时无限循环；beta67 boot #2 空等 600s，存在 FAT dirty/拔电风险。
6. **PCM-only 环境 audio-hotplug 误报失败**：对隐藏的 Kodi 设置 `eac3passthru/dtshd/truehd` 调 JSON-RPC 返回 `-32602 Invalid params`，被计入 fail（`applied ok=5 fail=3`），导致 `audio-last-cap` 基线不更新并反复触发。
7. **旧版真机自检 v4.9 未能识别这些失效**：beta67 上 v4.9 仍报 PASS=104/WARN=1/FAIL=0，无法识别 UI 无焦点、0 字体、崩溃循环和 ABI 错折叠。

> 本机（vm）没有 ARM 交叉工具链和 Kodi 构建目录，**无法在本机重编 `kodi.bin` 或生成 beta68 镜像**；本次完成了源码修复、构建期产物门禁、真机应急恢复与门禁复测，beta68 必须由 WB 构建机 clean build 发布。

---

## 二、关键证据（beta67 真机与产物）

### 2.1 二进制 ABI 证据（本地 `%TEMP%\kodi-beta67.bin` 与真机 `/usr/lib/kodi/kodi.bin` 同 MD5）

- MD5：`70d6080f470193527b26588b9f2519db`，大小 `23189960` bytes，Kodi build `2026-12-19 19:10:16`，GCC 14.2.0，ARM32 LE ET_EXEC。
- `.dynsym`：
  - `_ZN11PERIPHERALS11CPeripheral15PersistSettingsEb`：`st_value=0xda44cc`，`st_size=0`；
  - `_ZN11PERIPHERALS11CPeripheralD1Ev` / `D2Ev`：同地址 `0xda44cc`，`st_size=40`；
  - CPeripheral 虚表 address point `0x0144423c`，offset `+0x6c` 槽（`0x014442a8`）值为 `0xda44cc`（正常应指向 PersistSettings 本体）；
  - D2 在 `0xda44cc` 共 40 字节，仅保留 prologue 与自递归 `bl 0xda44cc`，无 epilogue/返回指令；
  - `CPeripheralKeyboard/Mouse/HID/Joystick/CecAdapter` 的 D1/D2/D0（共 12 个地址）同样无返回指令，最后 `bl 0xda44cc` 后直接落入字面量池；
  - 另发现 5 组跨类零长度函数别名（证明是全局 ICF 错折叠而非单点源码问题）：
    - `DVDStateSerializer::DVDStateToXML` / `CBlurayStateSerializer::BlurayStateToXML` ↔ `CDVDInputStreamNavigator::GetState` @ `0x5eb274`
    - `CWakeOnAccess::SaveToXML` ↔ `CWakeOnAccess::SaveMACDiscoveryResult` @ `0xdebdfc`
    - `CMediaSourceSettings::Save(string const&)` ↔ `CMediaSourceSettings::Save()` @ `0xc21e3c`
    - `CFavouritesService::Persist` ↔ `CFavouritesService::Save(CFileItemList const&)` @ `0xa01088`
    - `CPeripheral::PersistSettings(bool)` ↔ `CPeripheral::~CPeripheral` @ `0xda44cc`
- 源码核对：Kodi 源码 `avdvplus/xbmc @ e0614d7a...` 的 `xbmc/peripherals/devices/Peripheral.cpp/h` 正常（析构调用 `PersistSettings(true); m_subDevices.clear(); ClearSettings();`，PersistSettings 为正常 XML 持久化，无 `noreturn` 属性）。因此不是源码写错，是**构建产物被错误折叠**。
- 触发链：按键 → `CPeripheralKeyboard::OnKeyPress` → `CPeripheralKeyboard::SetLastActive` → `CPeripheral::SetLastActive`（`0xda6184`，`0xda62f8 blx r3` 虚调用 vtable+0x6c）→ `0xda44cc` → 自递归耗尽栈（SP 跌到 `0xff5cc000`）→ SIGSEGV；core 栈顶首个非递归返回地址 `0xda62fc`。
- 归因：Kodi `package.mk` 显式 `PKG_KODI_USE_LTO="-DUSE_LTO=${CONCURRENCY_MAKE_LEVEL}"`，而 beta67 发布记录为“删除 Kodi stamp 与源码根后的增量编译 327/327，非全量 clean build”。GCC 14.2.0 + LTO/IPA-ICF 错合并；**必须禁用 LTO/ICF 并 clean 重编**。

### 2.2 运行日志证据

- `/storage/.kodi/temp/kodi.log`：
  - `UpdateResolutions: ProbeResolutions failed.`
  - `Loaded 0 TTF font file(s) for fontset 'Default' ... (total fonts: 0)`
  - `Control 1500 in window 13001 has been asked to focus, but it can't`
  - 20:39 热插拔后第二次启动恢复 `GUI format 1920x1080`、`Loaded 12 TTF font file(s)`，无焦点报错；但这只是导入手动重启后的恢复，不是持久修复。
- `boot-trace`：boot #2 Kodi 退出后 600s 未重新拉起；`boot-trace.sh` 持续 remount rw/sync。
- `audio-hotplug.log`：PCM-only 下 `applied ok=5 fail=3`（eac3/dtshd/truehd 返回 `-32602 Invalid params`）。

---

## 三、本轮源码修复清单（全部已在本仓库落地）

| 文件 | 修复内容 |
|---|---|
| `projects/Amlogic-ce/packages/mediacenter/kodi/package.mk` | 删除 Kodi LTO 启用逻辑；`PKG_KODI_USE_LTO=""`，`CFLAGS/CXXFLAGS += -fno-lto -fno-ipa-icf`；`configure_package` 打印 `[R164] Kodi: disable LTO + IPA-ICF`；安装 `verify-kodi-bin.py` 并在 `debug_strip` 后对打包前的 `kodi.bin` 强制运行 ABI 门禁（失败中止构建）；新增 `[R164] Kodi: disable LTO + IPA-ICF` 日志标记 |
| `projects/Amlogic-ce/packages/mediacenter/kodi/scripts/verify-kodi-bin.py`（新增） | ELF32-LE ARM 产物门禁：拒绝非 `_start` 的零长度 FUNC 与有长度 FUNC 同址的 ICF 别名；校验 `PersistSettings` 存在、size>0、与 D1/D2 不同址且有返回指令；校验 CPeripheral D2/D0 及 Joystick/Mouse/HID/Keyboard/CecAdapter 家族析构（如存在）有返回指令；校验 vtable+8+0x6c 槽指向 PersistSettings 本体且不等于 D2；`--self-test` 覆盖 good PASS / alias FAIL / no-return FAIL |
| `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r164-wizard-focus.py`（新增） | 构建期移除向导 XML button 1500/1501 的 `<visible>!String.IsEmpty(Control.GetLabel(...))</visible>`，保留/补齐唯一 `<visible>true</visible>`；幂等并做 XML 良构与残留检查 |
| `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/package.mk` | `post_patch()` 在 R158 补丁之后调用 R164 向导焦点补丁 |
| `projects/Amlogic-ce/packages/mediacenter/kodi/scripts/kodi.sh` | 新增 `run_limited` shell 看门狗：gdb 普通回溯 25s / enhanced 45s，超时 `TERM → 2s → KILL`，rc=143/137 写日志并继续删除 core、走正常崩溃处理，不再卡死 kodi.service；`aml-wait-for-dispcap.sh` 写 pending 标记后监听 `disp_cap` 恢复（最多 10 分钟），恢复后 `kill -TERM` 当前 `kodi.bin` 由 systemd 重启以重载字体/分辨率；顺手修复 shellcheck 历史告警（带引号 mv/kill、`[ -a ]` 拆 `&&`、崩溃日志清理改 while read 等） |
| `projects/Amlogic-ce/packages/mediacenter/kodi/scripts/aml-wait-for-dispcap.sh` | 等待超时 60s→90s；清理旧 `/run/kodi-dispcap-pending`；只有在超时且 `disp_cap` 仍为空时写 pending 标记 |
| `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/systemd/system/boot-trace.service` | 增加 `Conflicts=shutdown.target`、`Before=shutdown.target`、`TimeoutStopSec=5`、`KillSignal=SIGTERM` |
| `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/boot-trace.sh` | 增加 `MAX_TRACE_SECONDS=180` 有界取证与 `TRACE TIMEOUT` 收尾；`trap 'restore_flash_ro; exit 0' TERM INT`；正常超时/中断都收敛 `/flash` 挂载状态并退出 |
| `packages/addons/script/dune-features/scripts/audio-hotplug.py` | `_rpc_call` 保留结构化 error；新增 `is_ignored_setting_error` / `apply_policy`：-32602 隐藏设置按 `skip` 中性处理，只有真实失败才阻止 `audio-last-cap` 基线更新；日志 `applied ok= skip= fail=`；`--self-test` 覆盖隐藏/真实错误与基线条件 |
| `packages/addons/script/dune-features/scripts/dune-selftest.sh` | 版本 `4.9`→`5.0`；新增 20h 节：向导 1500/1501 动态 visible 检查、`verify-kodi-bin.py` 运行态 ABI 门禁、kodi.sh gdb 看门狗/EDID 自愈标记、dispcap pending/90s、boot-trace shutdown 约束/180s、`disp_cap` 非空、`kodi.log` 0 TTF/ProbeResolutions failed/focus failed、卡死 gdb 进程检查 |
| `scripts/lint-scope.txt` | 纳入新增 Python 脚本与 `kodi.sh` / `aml-wait-for-dispcap.sh` |
| `scripts/smoke-test-dune` | 新增 34i R164 回归（Kodi 禁 LTO/ICF + verify gate 自测、向导补丁幂等+XML 良构、kodi.sh 看门狗/EDID 自愈、dispcap pending、boot-trace 约束、audio-hotplug self-test、selftest v5.0 项）；更新旧版本正则兼容 5.x |

---

## 四、本机验证结果（2026-12-19，vm）

| 验证项 | 结果 | 说明 |
|---|---|---|
| `python3 -m py_compile`（新增/修改 py） | PASS | 无语法错误 |
| `sh -n`（所有修改 sh） | PASS | 无语法错误 |
| `python3 projects/.../verify-kodi-bin.py --self-test` | PASS | good PASS / alias FAIL / no-return FAIL |
| `python3 projects/.../verify-kodi-bin.py %TEMP%\kodi-beta67.bin`（Windows 本地真实 beta67 产物） | **FAIL（预期）** | 检出 6 条零长度别名、PersistSettings size=0/与 D1/D2 同址、D2/D0 无返回、vtable 槽指向析构；exit 1，证明门禁能拦住 beta67 |
| R164 向导 XML 补丁（真实上游 `/tmp/ces` XML） | PASS | 幂等；`1500`/`1501` 各剩唯一 `<visible>true</visible>`，无 `Control.GetLabel(150x)` 残留；XML 解析通过 |
| `python3 .../audio-hotplug.py --self-test` | PASS | -32602 skip、真实错误 fail、基线更新条件通过 |
| `bash scripts/lint.sh`（`-v`） | **FAIL=0 SKIP=1** | SKIP=1 为 host 缺 aarch64 交叉 ASan 工具链（与基线一致） |
| `bash scripts/smoke-test-dune`（无镜像构建树） | **PASS=282 FAIL=0 SKIP=112** | 112 条为无 `build.*/image`/target tar 的镜像级 SKIP；34i R164 全部 PASS |
| 真机（beta67）现场应急 | 已临时生效 | 见下节；`systemctl restart kodi.service` 后新日志 `Loaded 12 TTF`、向导 XML 无 `Control 1500 ... focus` 报错，kodi 进程存活（PID 8086，21:37 起） |

> 仍待 WB 构建机验证：真实 ARM clean build 下 `verify-kodi-bin.py` 对 beta68 `kodi.bin` 输出 `[R164] kodi.bin ABI 门禁 PASS`；以及真机完整人工验收（见下节）。

---

## 五、真机现场应急恢复（仅临时，不能替代 beta68 重刷）

已通过本地 SSH 对当前 beta67 设备（`192.168.1.12`）做**运行期 bind-mount 应急补丁**，不改 `/flash` 固件、不覆盖用户数据：

- 备份原始文件：
  - `/storage/.r164/kodi-beta67-orig.bin`（MD5 `70d6080f470193527b26588b9f2519db`）
  - `/storage/.r164/kodi-beta67-fixed.bin`（MD5 `792b85b5350aa52b31c56807ecc0cd8e`）
- 二进制修补方式：把以下 12 个文件偏移处的首条指令改为 ARM `bx lr`（`1e ff 2f e1`），使 CPeripheral 家族析构与 PersistSettings 别名入口立即返回（临时规避自递归崩溃；会跳过外围对象析构清理，仅应急）：
  - `0xd9c4cc`（CPeripheral D1/D2 + PersistSettings）、`0xd9c504`（CPeripheral D0）
  - `0xd9c5a4` / `0xd9c960`（Joystick D1/D2、D0）
  - `0xd9c98c` / `0xd9c9f8`（Mouse D1/D2、D0）
  - `0xd9f344` / `0xd9f468`（HID D1/D2、D0）
  - `0xda0e78` / `0xda0ed8`（Keyboard D1/D2、D0）
  - `0xda16c4` / `0xda1aa4`（CecAdapter D1/D2、D0）
- 向导 XML 修补：`/storage/.r164/wizard-fixed.xml`（移除 1500/1501 动态 visible），绑定到 `.../service-CoreELEC-Settings-wizard.xml`。
- 绑定挂载：把上述两个修补文件 bind-mount 覆盖 `/usr/lib/kodi/kodi.bin` 与向导 XML，随后 `systemctl restart kodi.service`。
- 重启保持：写入 `/storage/.config/autostart.sh`（**MD5 守卫**：仅当 `/usr/lib/kodi/kodi.bin` MD5 仍为 beta67 的 `70d6080f470193527b26588b9f2519db` 时才应用 bind-mount；升级 beta68 后 MD5 变化会自动 skip，不会覆盖新固件）。日志记录 `/storage/.config/r164-emergency.log`。
- 升级 beta68/重新刷机后建议清理（可选；不清理也只会 skip）：
  ```sh
  rm -f /storage/.config/autostart.sh
  rm -rf /storage/.r164
  ```
- **重要**：此应急补丁会让 `verify-kodi-bin.py` 仍报 FAIL（符号表仍是错折叠后的产物，仅机器码入口被改为返回），所以**不能作为可发布产物**；必须 WB clean 重编 beta68 并重新刷机/OTA。

---

## 六、未解决项与边界（交给 WB / 下一轮）

1. **beta67 镜像本身仍是有缺陷产物**：本机无工具链，不能重新生成 `kodi.bin`/img.gz；必须 WB 按 `docs/R164_NEXT_ROUND_EXECUTION.md` 执行 **Kodi clean build** 发布 beta68，并撤下 beta67 下载/公告。
2. **其他 5 组零长度别名与派生类析构无返回**：本轮通过禁用 Kodi LTO + `-fno-ipa-icf` 从构建配置根治；需 WB 在 beta68 构建日志中确认 `[R164] Kodi: disable LTO + IPA-ICF`、`verify-kodi-bin.py PASS`，并由构建机独立复核 `.dynsym` 无零长度别名。
3. **硬件/噪声类**：WiFi 运行时 `country 00: DFS-UNSET` 与配置层 CN 不一致仍是 selftest v5.0 的已知 WARN/信息项，非本次死机原因，本轮不强行改 regdb/驱动。
4. **r164 应急补丁的清理**：若 WB 通过 OTA 把 beta67 直接升级到 beta68，`autostart.sh` 的 MD5 守卫会跳过（安全）；仍建议发布说明提醒已打补丁用户刷机后删除 `/storage/.config/autostart.sh` 与 `/storage/.r164`（或由 OTA 脚本处理，若 WB 评估需要）。
5. **gdb 对损坏 core 的超时**：普通回溯 25s、enhanced 45s 可能损失部分栈信息，但保证崩溃处理不阻塞服务重启；后续如需要完整栈可在 debug 配置下单独手动执行并保留 core 备份。
