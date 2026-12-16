# PPPoE 备用宽带拨号方案与验证报告（R78 / rc129）

## 1. 目标与范围

用户要求把此前评估为“有条件可移植”的 **PPPoE 备用通道**落地，作为普通有线网络之外的备用宽带拨号方式。

| 项目 | 结论 |
| --- | --- |
| 固件线索 | 腾讯极光 4 Pro `ro.vendor.platform.has.pppoe=true`；Dune 固件无此属性 |
| 内核现状 | `projects/Amlogic-ce/devices/Amlogic-ng/linux/linux.aarch64.conf` 已有 `CONFIG_PPP=m`、`CONFIG_PPPOE=m`、`CONFIG_PPP_ASYNC=m` 等模块，无需改内核配置 |
| 缺口 | 镜像无用户态 `pppd` / `pppoe.so`，且无拨号配置入口（`android-super.py features` 因此报告 `pppoe=missing`） |
| 落地方式 | 新增 `ppp` 用户态包（`pppd` + Roaring Penguin `pppoe.so` + `pppoe-discovery`）+ `pppoe.service` + `pppoe-ctl.sh` + `dune-control` 系统菜单「PPPoE 宽带拨号（备用）」 |
| 默认行为 | 未配置时服务直接退出，不影响普通有线/无线网络；只有用户填写账号并连接后才启用拨号 |

安全约束：

- 账号/密码配置保存到 `/storage/.config/pppoe/pppoe.conf`，目录 `0700`、文件 `0600`；密码不出现在命令行参数、菜单日志或状态输出中。
- 运行时 pppd 选项写入 `/run/pppoe/pppd-options.conf`（`0600`），通过 `file` 交给 pppd，避免 `ps` 泄露密码。
- 脚本解析配置不使用 `eval`/`source`，逐行 key=value 读取；pppd 配置中的账号密码做反斜杠/引号转义。
- 状态展示诚实区分「未配置 / 已禁用 / 未连接 / 拨号中（接口存在无 IP）/ 已连接（显示 IP）」，启动服务不等于已拿到 IP。

## 2. 实现设计

### 2.1 `ppp` 用户态包

- 新增 `packages/network/ppp/package.mk`，使用 ppp 2.4.9 官方源码，`PKG_TOOLCHAIN="manual"`。
- 关闭非 PPPoE 备用场景不需要的 `FILTER`（libpcap）、`CHAPMS`/`MPPE`（省去 openssl 依赖）、`USE_EAPTLS`；保留 PAP、CHAP-MD5（`chap-md5.c`）等 PPPoE 常用认证。
- 补丁 `patches/ppp-01-minimal-pppoe.patch`：关闭上述选项；`patches/ppp-02-runtime-paths.patch`：把 pppd 的 pid/tdb/临时 resolv 路径放到 `/run/ppp/`，避免 `/etc/ppp` 只读。
- 安装：`/usr/sbin/pppd`、`/usr/sbin/pppoe-discovery`、`/usr/lib/pppd/2.4.9/pppoe.so`（含 `rp-pppoe.so` 兼容符号链接）、空的 `/etc/ppp/options`（pppd 会读取系统 options 文件，缺失会直接退出）。
- 在 `projects/Amlogic-ce/devices/Amlogic-ng/options` 的 `ADDITIONAL_PACKAGES` 加入 `ppp`（R78）。

### 2.2 拨号控制脚本与服务

- 新增 `packages/addons/script/dune-features/scripts/pppoe-ctl.sh`：
  - `--status`：读取配置并检测 ppp 接口/IP，输出状态（不输出密码）。
  - `--connect`：校验配置与网口，将 `PPPOE_ENABLED=1` 写回配置，`systemctl restart pppoe.service`。
  - `--disconnect`：将 `PPPOE_ENABLED=0`，`systemctl stop pppoe.service`（保留账号密码）。
  - `--run`：systemd 前台入口；读取配置，仅在 `PPPOE_ENABLED=1` 时加载 `ppp_generic`/`pppoe` 模块、查找 `pppoe.so`、生成 0600 运行时选项并 `exec pppd nodetach file ...`。支持 `SYSROOT`、`PPPD_BIN`、`SYSTEMCTL_BIN`、`PPPOE_PLUGIN` 环境变量便于离线 mock 测试。
  - `--ip-up` / `--ip-down`：由 pppd `ip-up-script` / `ip-down-script` 调用；写入/恢复 `/run/libreelec/resolv.conf`（通过 `cat >` 跟随符号链接，不破坏 ConnMan 的 symlink），处理 `DNS1`/`DNS2`。
- 新增 `pppoe-ip-up.sh`、`pppoe-ip-down.sh` 小包装脚本，转发到 `pppoe-ctl.sh --ip-up/--ip-down`。
- 新增 `packages/addons/script/dune-features/system.d/pppoe.service`（`Type=simple`，`ExecStart=/usr/lib/coreelec/pppoe-ctl.sh --run`，`Restart=on-failure`），`package.mk` 的 `post_install` 中 `enable_service pppoe.service`。
- 不修改 ConnMan 默认配置；PPPoE 仅通过 `defaultroute`/`replacedefaultroute` 在拨通后接管默认路由，断开后由 pppd 清理，普通网络策略保持不变。

### 2.3 Kodi 控制菜单

- `dune-control/default.py`：
  - 系统菜单新增「PPPoE 宽带拨号（备用）」（`30600`）进入 `menu_pppoe()`。
  - 动态菜单：状态（`30601`）、配置账号（`30602`）；已配置时额外显示「连接 / 重新拨号」（`30606`）、「断开连接（保留配置）」（`30607`）。
  - 配置流程用 `xbmc.Keyboard`（密码 `hidden=True`）依次输入宽带账号、密码、网口（默认 `eth0`）；校验非空/长度/无换行/网口字符白名单后，以 Python `os.open(..., 0o600)` 原子写配置（`PPPOE_ENABLED=1`），再调用 `pppoe-ctl.sh --connect`；启动成功仅提示“已启动 PPPoE 拨号，请在状态中确认是否获取 IP”，不假报已连接。
  - 断开调用 `--disconnect`；状态调用 `--status` 并用 `textviewer` 展示。
- 中英 `strings.po` 新增 `30600`–`30610`，保持双语 key 对齐与中文非空。

## 3. 测试计划

- `scripts/smoke-test-dune` 第 6 节新增 R78 静态与动态测试：
  - `ppp` 包/补丁/服务/选项注册与内核 `CONFIG_PPPOE=m` 检查；
  - `pppoe-ctl.sh` 在临时 `SYSROOT` 中用 fake `pppd`/`systemctl`/`ip` 测试：特殊字符密码转义、配置校验、启用/停用、`--run` 生成 0600 选项并调用 fake pppd、禁用时不启动、`--status` 显示连接/IP 且不泄露密码、`--ip-up/--ip-down` 更新并恢复 resolv.conf 且保持符号链接；
  - `default.py` mock Kodi 模块测试：配置写入权限 600、输入取消/非法值不写入、连接/断开/状态调用与通知、系统菜单 index 5 路由。
- 本地额外用 gcc native 编译 pppd 2.4.9 + pppoe.so，并用 `pppd file ... dryrun dump` 验证生成的包含特殊字符密码的选项文件能被 pppd 解析且成功加载 `pppoe.so`；随后因测试 VM 无 `/dev/ppp` 在内核能力检查处退出（环境限制，非语法错误）。真机 aarch64 交叉构建与真实宽带拨号需上机验证。
- 跑完整全家桶（lint / ant validate audit kdk lint / verify-kdk / skin_audit / shellcheck style / compileall / pyflakes / smoke）两轮，提交并推送 `coreelec-21-cpm`。

## 4. 执行清单

- [x] 编写本方案文档
- [x] 新增 `ppp` 2.4.9 包与最小化/路径补丁，注册到 Amlogic-ng `ADDITIONAL_PACKAGES`
- [x] 新增 `pppoe-ctl.sh`、`pppoe-ip-up.sh`、`pppoe-ip-down.sh`、`pppoe.service`
- [x] `dune-control` 增加 PPPoE 菜单、配置读写、连接/断开/状态入口与中英字符串
- [x] `scripts/smoke-test-dune` 增加 R78 静态/mock 测试
- [x] native pppd `dryrun` 验证选项与转义
- [x] 执行全家桶与冒烟测试（第一轮）
- [x] 修复问题并二次复测
- [x] 提交并推送 `coreelec-21-cpm`
- [x] 更新本文档结果

## 5. 验证结果

- 第一轮全家桶（`/tmp/r78-toolsuite-1.log`）：`scripts/lint.sh` FAIL=0 SKIP=0；ant `validate audit kdk lint` BUILD SUCCESSFUL；`verify-kdk` errors=0 warnings=0（muted=517）；`skin_audit` 全部通过；dune-features `shellcheck -S style` 0 告警；`compileall` / `pyflakes` 通过；`smoke-test-dune` PASS=207 FAIL=0 SKIP=104（R78 18 项 PASS）。
- 复测前代码审计发现并修复 1 处运行时问题：`ppp-02-runtime-paths.patch` 将 pppd pid/tdb/临时 resolv 指向 `/run/ppp/`，但 `pppoe-ctl.sh --run` 原先只创建 `/run/pppoe`，未创建 `/run/ppp`；已补 `mkdir -p "$SYSROOT/run/ppp"` 并在 R78 smoke 增加目录断言。
- 第二轮全家桶（`/tmp/r78-toolsuite-2.log`、`/tmp/smoke-r78-3.log`）：上述项目全部通过，`smoke-test-dune` 仍为 PASS=207 FAIL=0 SKIP=104，R78 18 项 PASS。
- 说明：当前执行环境没有完整 CoreELEC 构建产物与真机，aarch64 交叉编译和真实 PPPoE 拨号未在本机执行；`packages/network/ppp/package.mk`、补丁 apply、native gcc 编译与 pppd 选项解析/插件加载已验证。
