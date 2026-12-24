# WB 交接单 — R236 / beta91（腾讯极光 4 Pro 硬件复核 + DuneRemote v1.3.12 配套）

日期：2026-12-24  
仓库：`beta23-src`，分支 `coreelec-21-cpm`，源码目标 `1.0.1R1beta91`（未构建）。  
关联：`docs/fix/R236_aurora4pro_duneremote_compat.md`；App 侧 `DuneRemote` v1.3.12（versionCode 24），APK 在本机构建交付。

## 一、本轮改动（必须随镜像构建）

1. `projects/Amlogic-ce/devices/Amlogic-ng/options`
   - `DUNE_RELEASE_TAG="1.0.1R1beta91"`
   - `AVAHI_DAEMON="yes"`（原 `no`）
2. `packages/addons/script/dune-features/package.mk`：`PKG_VERSION="1.0.10"`
3. `packages/addons/script/dune-features/scripts/dune-selftest.sh`：`SELFTEST_VER="6.2"`，新增 20n（4Pro DTB 节点 / Avahi / Kodi Zeroconf / 9090 绑定）
4. `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta91`（新增）
5. `scripts/smoke-test-dune`（版本断言 + R236 静态/mock 门禁）、`README.md`、`docs/fix/R236_*.md`、本文件
6. 未改 Kodi 补丁、皮肤、TinyPPI、dune-control、内核/DTB。

## 二、构建注意

- 因 `AVAHI_DAEMON` 由 no 改 yes，Kodi 的配置会改变（`ENABLE_AVAHI=ON`、`HAS_ZEROCONF`），**必须删除 Kodi 旧解压目录与 `image/.stamps/kodi`（以及相关 avahi/nss-mdns stamp）后重新配置/编译 Kodi**，不能复用旧 `kodi.bin`。
- 预期新增 rootfs 依赖/文件：`/usr/sbin/avahi-daemon`、`/etc/avahi/avahi-daemon.conf`、`/usr/share/services/avahi.conf`、avahi-defaults.service / avahi-daemon.service（enabled）、nss-mdns（libnss_mdns）与 dbus 依赖。构建前确认 `packages/network/avahi`、`packages/network/nss-mdns` 可编译（上游 CoreELEC 默认构建，风险低）。
- 仍需合并 beta83–beta90 未构建项：R235 TinyPPI 2.13.0（系统版 + `.dune_web_default_v2`）、R234 审计修复、R233 补丁 119/120、R232 补丁 118、R231 补丁 117/皮肤 rc169、R230 补丁 114–116 等；本轮不重复列其细节，按 beta90 交接单继承。

## 三、构建后安装树校验（WB 执行）

```bash
test -x target/usr/sbin/avahi-daemon
test -f target/etc/avahi/avahi-daemon.conf
test -f target/usr/share/services/avahi.conf
grep -q 'enabled' target/usr/lib/systemd/system/multi-user.target.wants/avahi-daemon.service 2>/dev/null || ls -l target/usr/lib/systemd/system/multi-user.target.wants/avahi-daemon.service
ls target/usr/share/kodi/addons/script.tinyppi/addon.xml   # 2.13.0
grep -a '_xbmc-jsonrpc-h._tcp' target/usr/lib/kodi/kodi.bin >/dev/null && echo zeroconf-ok
# 检查镜像版本号与 release-notes
grep -E '1\.0\.1R1beta91|dune-selftest v6\.2|dune-features 1\.0\.10' target/etc/os-release target/etc/release-notes
```

> 若实际包安装路径为 `target/usr/lib/kodi/kodi.bin` 之外的路径，按镜像实际路径核对 `kodi.bin` 中 Zeroconf 发布串。

## 四、真机验收清单（beta91）

1. **系统与服务**
   - [ ] `cat /etc/os-release` / `/etc/release-notes` 显示 `1.0.1R1beta91`
   - [ ] `systemctl status avahi-daemon` active；`/storage/.cache/services/avahi.conf` 存在
   - [ ] `ps` 有 `avahi-daemon` 与 `kodi.bin`；无 avahi/zeroconf 报错
   - [ ] 自检：`sh /usr/lib/coreelec/dune-selftest.sh`（v6.2）；检查 20n：
     - `[PASS] 4Pro 设备树型号`、`[PASS] 4Pro 硬件节点`
     - `[PASS] Avahi mDNS 打包`、`[PASS] Avahi 运行时`、`[PASS] Kodi Zeroconf`
     - 9090 项：`[PASS]`（0.0.0.0）或 `[INFO] 仅监听 127.0.0.1:9090`（默认）
2. **DuneRemote v1.3.12 扫描/连接**
   - [ ] 手机与 4Pro 同一 Wi-Fi/局域网；手机首次打开 App，Android 17 上弹出“本地网络”权限，允许后扫描
   - [ ] 连接弹窗点击“扫描局域网设备”，能发现 4Pro；点选后填入 IP/8080
   - [ ] 使用 `kodi/kodi`（或用户修改后的密码）连接成功；遥控方向/OK/返回/主页/音量/播放暂停/停止/字幕/音轨/文字输入/截屏/播放信息正常
   - [ ] 断开后重连；HTTP 轮询正常；未开启 9090 全接口时 App 日志不刷屏（失败 WARN 后降级）
3. **TinyPPI 2.13.0 / 8099**
   - [ ] `ss -ltnp | grep 8099` 有监听；自检 20j-6 通过（无旧 `.dune_web_default_v1` 阻塞）
   - [ ] App 设置→监控增强：默认端口 8099、token 留空可测试通过；播放视频时监控页显示 TinyPPI 卡（HDR/VS10/指标）；关闭/失败可回退 InfoLabels
4. **Emby / 播放**
   - [ ] App 媒体→Emby 登录、浏览、搜索、收藏、触发扫描；详情页播放能下发 Kodi `Player.Open`（STRM/302 场景）
   - [ ] 播放 ISO/MKV、暂停/恢复、音轨/字幕切换；返回键退出播放回媒体库
5. **原厂蓝牙遥控 / 关机 / WOL**
   - [ ] CoreELEC 设置→蓝牙 配对原厂腾讯极光 4 Pro 遥控；方向/OK/返回/主页/音量/菜单/信息/电源键可用
   - [ ] App 电源键或原厂遥控关机后，主机进入关机状态（R230 链路）；再次上电正常启动
   - [ ] （可选）`config.ini` 加 `wol=1` 后测试 App WOL；未开启则记录为不支持远程开机
6. **日志与残留**
   - [ ] `kodi.log` 无 `Zeroconf`/`avahi` 错误；无旧 `script.tinyppi` 2.7.6 残留；无 20n 新增 FAIL
   - [ ] 抓取完整日志包（含 `dune-selftest-v6.2-*.txt`、journal、kodi.log/old、dmesg）

## 五、回滚

- 真机若 Avahi 导致网络异常：删除 `/storage/.cache/services/avahi.conf` 并 `systemctl disable --now avahi-daemon`（或删除 `avahi.conf` 后 `systemctl restart avahi-daemon`），不影响已有 8080/8099 与手动 IP 连接；镜像级回滚用上一版 WB 镜像。
- App 可回退安装 `apk/DuneRemote-v1.3.11.apk`（覆盖安装保留配置；Android 16 及以下无差异）。

## 六、WB 构建与发布回填（2026-12-24）

- 源码基线 `85be878af0`（R236，含 R227–R235 累计未构建修复），`DUNE_RELEASE_TAG=1.0.1R1beta91`；按 §二删除旧 Kodi 解压目录与 `image/.stamps/kodi`、`.stamps/kodi` 后重编 Kodi（`AVAHI_DAEMON=yes` → `ENABLE_AVAHI=ON` / Zeroconf）。
- 构建侧处置：TinyPPI 2.13.0 源码在 `ghfast.top` 代理 404，改从官方 codeload 下载并校验 SHA256 `aa8dc61d...` 后缓存；预缓存 avahi 0.8（`060309d7...`）与 nss-mdns 0.15.1（`2d1b8de2...`），未改动仓库包定义。
- release 17m42s + mkimage 1m36s 均退出码 0；§三安装树校验全部 PASS（avahi-daemon、avahi.conf、services/avahi.conf、6 个 libnss_mdns、kodi.bin `_xbmc-jsonrpc-h._tcp`、TinyPPI 2.13.0、skin rc169、dune-control 1.0.15、dune-selftest v6.2、os-release/release-notes `1.0.1R1beta91`）。
- 两轮全量 aarch64 ASan 全家桶复测（15 项命令）全绿：`lint.sh -v` FAIL=0 SKIP=0、`asan-aarch64.sh` EXIT=0、`audit-extra-scope.sh` FAIL=0 SKIP=0、`verify-kdk --strict` errors=0 warnings=0、`smoke-test-dune` PASS=460 FAIL=0 SKIP=29、`ci-local.sh` 11/11 FAIL=0 SKIP=0、`compile_check_all.sh` 43/43、`compile_check_dvl5.sh` 2/2、FastVFS harness 68/0 与 42/0、Emby mock 99/0。
- 产物 SHA256：`Dune-HD-Pro-Vision-4K_1.0.1R1beta91.tar` `c8f7fc94807dac3a4231fa013bb501d180ac1d498cf08e2d611236e6bc7179e2`；`-Generic.img.gz` `ed493f474c1874cbd2559573b48b4ae9ec704f9609a7c9037780317f1c5ff254`；`kodi.bin` `8a87519d7f4097fba43a1f18fd400e2f5e4d6fa5106c494614afd5c0ca8dc494`；`dtb.img` `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553`；站点 `dune-selftest.txt` v6.2 `ce24fd8d6ec3fbfd9745338e1a447f0ce3479a8d5360bee80b8f40a84fa3c4b2`。
- 站点与对外更新日志已同步（beta91 双包、v6.2 自检、回归矩阵第 25 条、用户视角更新日志），beta82 旧包已从站点移除；完整回执 `docs/fix/BETA91_WB_BUILD_RECEIPT.md`，本轮问题总结与修复结果 `docs/fix/R227-R236_issue_summary_and_fixes.md`。§四真机验收清单仍待执行。
