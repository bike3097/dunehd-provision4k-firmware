# R254 两轮门禁与推送记录

版本：`1.0.1R1beta101`（源码修改，未 WB 构建）
基线：`1.0.1R1beta100`（R253，提交 `a6167ebb61`）
日期：2026-12-26（Asia/Shanghai）
环境：本机 2 核 4GB 沙箱；aarch64 交叉工具链 `/tmp/crossbin/aarch64-linux-gnu-`（`aarch64-linux-gnu-gcc (Ubuntu 11.4.0-1ubuntu1~22.04.4) 11.4.0`，源 `/home/user/.local/crossroot`）

## 一、内核补丁与基线验证

| 项目 | 结果 |
| --- | --- |
| 内核源码基线 | `avdvplus/linux-amlogic` `fb3ddc33631576a725322e2fd53aff03f4f626b8`，Makefile 4.9.269，SHA256 复核 OK |
| 上游 LTS 对比 | Linux 4.9.337（4.9 EOL 最终版）68 个增量补丁（115,098 行 diff）、`linux-4.9.y` 3,805 个稳定提交；整包试打产生 47 个 `.rej` |
| 回填清单 | 304 个提交（297 clean + 7 按 4.9.269 基线适配），`docs/fix/R254_upstream_backports.tsv` 共 305 行（含表头） |
| `linux-12-r254-stable-security-backports.patch` | 228 文件，+2534/-1102 行；干净 4.9.269 树 `patch -p1 --dry-run --fuzz=0 --batch` rc=0，无 `.rej/.orig` |
| `linux-13-r254-irq-debug-static-key.patch` | 4 文件，+35/-6 行；干净 4.9.269 树 `patch -p1 --dry-run --fuzz=0 --batch` rc=0；含 `EXPORT_SYMBOL_GPL(irq_check_enabled)` |
| 现有补丁组合 | 在按 CoreELEC 顺序叠加现有设备/平台补丁的源码树上追加两补丁零 fuzz 通过（`linux-09/03/temp-02` 三个历史补丁因 vendor 上下文差异需默认 fuzz，属基线现状） |
| `oldconfig` 配置核对 | `CONFIG_BPF_UNPRIV_DEFAULT_OFF=y`、`SLAB_FREELIST_RANDOM=y`、`STRICT_DEVMEM=y`、`# CONFIG_IO_STRICT_DEVMEM is not set`、`# CONFIG_DEVKMEM is not set`、`# CONFIG_SCHEDSTATS is not set`、`# CONFIG_DEBUG_ATOMIC_SLEEP is not set`、`CONFIG_DEFAULT_BBR=y`、`# CONFIG_DEFAULT_CUBIC is not set`、`CONFIG_DEFAULT_TCP_CONG="bbr"` 全部保留 |
| `make ARCH=arm64 Image modules` | 首轮 `make modules` 暴露 `irq_check_enabled` 在模块中未定义（inline 到模块未导出）；补 `EXPORT_SYMBOL_GPL` 后第二轮 `make -j4 Image modules` rc=0，生成 866 个 `.ko` |
| Image/vmlinux 产物（沙箱验证，不发布） | `arch/arm64/boot/Image` 30,863,368 字节，SHA256 `b57c76c60ee5ec114c5e44ef4c5255d3cfac6d0c87bf2f68e33a19a41254db6b`；`vmlinux` 37M，SHA256 `14b884ec6c3c6b44fbdc0ad8382277e17e395f12726f078b5c7420050bbd69a3` |
| 编译告警 | 全量构建阶段（kbuild3+kbuild4）47 条 warning 均为 Amlogic 原有驱动；增量 `Image modules`（kbuild5）0 warning；改动文件无新增 warning/error |
| 重点对象编译 | `mm/slub.o`、`kernel/bpf/core.o`、`kernel/bpf/syscall.o`、`kernel/sysctl.o`、`net/core/sock.o`、`net/unix/af_unix.o`、`net/unix/scm.o`、`drivers/amlogic/debug/debug_lockup.o`、`fs/ext4/xattr.o`、`fs/udf/namei.o`、`fs/cifs/link.o` 通过；`ip_set.ko`、`snd-usb-line6.ko`、`snd-bcd2000.ko`、`nf_conntrack_irc.ko`、`nf_conntrack_sip.ko` 等模块链接完成 |

## 二、两轮门禁

| 命令 | 第 1 轮 | 第 2 轮 |
| --- | --- | --- |
| `bash scripts/lint.sh` | rc=0，FAIL=0，SKIP=1（aarch64 ASan/qemu 工具未在 lint PATH；kdk errors=0 warnings=0） | rc=0，FAIL=0，SKIP=1（同上） |
| `bash scripts/smoke-test-dune` | rc=0，PASS=360，FAIL=0，SKIP=113（无构建产物镜像级判据） | rc=0，PASS=360，FAIL=0，SKIP=113（同上） |

对比基线（R253 后）：smoke 为 PASS=359 FAIL=0 SKIP=113；本轮新增 R254 门禁断言 1 条，PASS=360，FAIL 持续为 0。`lint.sh` 两轮均为 FAIL=0 SKIP=1，与 R253 相同。

## 三、R254 门禁覆盖要点

- `options` 为 `1.0.1R1beta101`，不残留 beta100；`release-notes-1.0.1R1beta101` 首行版本正确，含 R254 段与 beta100 及更早完整归档；
- Kodi 内置补丁 30 个不变；设备内核补丁目录由 7 个增至 9 个，新增两个文件存在且内容包含回填/static key 关键 token；
- 配置断言覆盖 10 个内核配置项及禁用旧值，`network.conf`/`qdisc.conf` 断言 bbr/fq/slow_start/tcp_no_metrics_save；
- `R254_upstream_backports.tsv` 断言 304 行数据、297 clean、7 manual；
- README 同步 beta101、R254 报告/WB 交接/TSV/两补丁名、Kodi 30 补丁口径，并保留历史 beta100 引用供历史门禁块使用；
- 历史 R250–R253 门禁块继续通过（版本断言已统一更新到 beta101，旧 release-notes 文件保留归档）。

## 四、本地验证边界

- 本地未执行真实 WB 镜像构建、`compile_check_all.sh`（缺 Kodi 基线 tar/compile_commands，按设计 SKIP）与真机验证；
- 内核编译使用沙箱 gcc 11.4 交叉工具链，与 WB 生产工具链不同；未做板卡启动、WiFi 吞吐、DV 播放、CIFS/UDF/蓝牙真实设备回归；
- 真机验收与 WB 构建步骤见 `docs/wb-followup-R254.md`。

## 五、提交与推送

- 主提交：`ff77f0c220`（`R254: 4.9.269 内核安全回填与热路径优化（beta101）`）
- 已推送：`a6167ebb61..ff77f0c220` 至 `github-dune:bike3097/dunehd-provision4k-firmware.git` 分支 `coreelec-21-cpm`
- 文档回填提交：本文件回填提交（紧随主提交之后推送）
## WB 实跑回填（beta103 已发布，2026-12-26）

R254 内核安全回填（补丁 12/13 + 10 项配置）已并入 beta103 由 WB 干净解包全量构建上线；内核全量 `Image modules` exit 0、901 模块、无未知符号；WB 构建期回退 `CONFIG_DEBUG_ATOMIC_SLEEP=y` 以导出 `__might_sleep` 供 `dhdpci.ko` 使用，其余 R254 配置保持；门禁与产物 SHA256 见 `docs/fix/BETA103_WB_BUILD_RECEIPT.md`。
