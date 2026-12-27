# R265 / beta110 门禁与交付记录

- 日期：2026-12-27
- 版本：`1.0.1R1beta110`（分支 `coreelec-21-cpm`，源码修复，待 WB 构建）
- 基线：`2028e60e11`（beta109 回执路径修正后）

## 一、门禁结果

| 检查 | 结果 | 说明 |
|---|---|---|
| `sh -n`（boot-trace.sh / dune-selftest.sh） | PASS | 两脚本语法通过 |
| `shellcheck -S warning`（上述两脚本） | PASS | 0 告警 |
| `scripts/lint.sh -v` | **FAIL=0 SKIP=1** | Python 52、Shell 65、C 1 全过；kdk errors=0 warnings=0 muted=0；SKIP=aarch64 交叉 ASan 缺工具链 |
| `scripts/audit-extra-scope.sh` | **FAIL=0 SKIP=2** | filteredmovies-source / python-ruff-FE9 / xml-scope / dtb-consistency PASS；SKIP=ant-full、aarch64-asan |
| `scripts/smoke-test-dune` | **PASS=368 FAIL=0 SKIP=113** | 版本/发布说明/selftest v6.9 与历史回归全部通过；SKIP=未检测到 WB 镜像构建产物 |
| c952e407 补丁 dry-run | PASS | `patch -p1 --dry-run` 命中 `bcmdhd.101.10.591.x/Makefile`，零 fuzz |
| 恢复包 squashfs 回读 | PASS | 11995 inodes，gzip block 512K；boot-trace 含 `capture_pstore`；模块 SHA256 为 103；`/etc/release` 为 beta109 |
| 恢复包 tar 结构 | PASS | 文件清单与官网 beta109 tar 逐项一致；`SYSTEM.md5` 已更新，`KERNEL.md5` 保持与原包一致 |

## 二、关键文件 SHA256

```text
d1dfc7dd1435ba0d751db4a9506e91b5f3ded669459c08e9dc6d6b1071406647  projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml/patches/001-R265-disable-dhd-fw-coredump-bugon.patch
bd93049e41ae7674c86199f8bcf52547a542bade4afff5e581b3150d949ce63a  projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/boot-trace.sh
5814451c266cf141073e58d8faab1accad6d102cb8e5daaac246f39189b203ea  packages/addons/script/dune-features/scripts/dune-selftest.sh
de8bda73e875f478023728727887588c5b2e383fe244e341f26e1586d79a2b19  projects/Amlogic-ce/devices/Amlogic-ng/options
029dcf7e724562baffd445ec879d6d388df8ca537da069ea4bbce290751ed77c  projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta110
e8e1ecf1df5bed42812a9a444c46f2e7f19fa0c5b08d48621ac44483cdaf33df  docs/fix/R265_beta109_bootloop.md
e0e7b0c39b9a00987d26fd9446f5ea66c7ad5e0ce9d46446b183cde593181001  docs/wb-followup-R265.md
```

## 三、应急恢复包

```text
文件：Dune-HD-Pro-Vision-4K_1.0.1R1beta109-hotfix1.tar
大小：257,075,200 bytes
SHA256：29401ea928595b39125170771269b9fe57a3cd7fe04010c53cb5ec5093c3d914
```

- 仅替换 beta109 镜像 `target/SYSTEM` 与 `SYSTEM.md5`：
  - `dhdpci.ko`：`d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`（103.20.56.42，beta105 已知可启动）；
  - `boot-trace.sh`：R265 pstore 早抓取；
  - squashfs 改 gzip 压缩（内核支持），原 LZO 内容逐项提取后重打包。
- 恢复包用于救砖，不满足“0 警告”最终目标；最终版本为 WB 构建的 beta110。

## 四、后续

- 提交并推送 `coreelec-21-cpm`。
- 按 `docs/wb-followup-R265.md` 执行 WB 增量/单包重建 `ap6xxx-aml` 并打包 beta110；回填构建产物 SHA256 与真机 pstore/WiFi 验收结果。
## 五、img 直刷包（SSH 不可用 / 无法 .update 时）

```text
文件：Dune-HD-Pro-Vision-4K_1.0.1R1beta109-hotfix1-Generic.img
大小：574,619,648 bytes
SHA256：e7dd5b2424e56a8c3719f70744ebfd420014262d9204d583ab29ab206216273b

文件：Dune-HD-Pro-Vision-4K_1.0.1R1beta109-hotfix1-Generic.img.gz
大小：约 253 MB
SHA256：9e80de654c685efb843d93eb8d7a408f70136b6642ca880a641c2a606dc3b502
```

- 基于官网 beta109 `Generic.img`（img SHA256 `22bcba66f80e42a7963ab7cb8eba5460608310e28d883253841bf8da818b3749`）制作，仅修改 FAT16 启动分区内 `/SYSTEM` 与 `/SYSTEM.MD5`。
- FAT 分区回读：`/SYSTEM` 234,061,824 B，MD5 `735f46dc8e41b06dcdc96def24d5bb40`；其余 KERNEL.IMG、DTB/DTB.IMG、aml_autoscript、CONFIG.INI、device_trees 等文件与分区 2 均未改动。
- 用于无法 SSH 或无法通过 `/storage/.update` 升级时，直接用 USB Burning Tool / 写卡工具刷写。

## 六、hotfix2 修正（hotfix1 的 SSH 登录缺陷）

- 现象：刷 hotfix1 后 SSH 提示密码错误，修改密码重启后仍无效。
- 根因：制作 hotfix1 时以普通用户解包/重打包，原 `/usr/cache/shadow` 权限为 `0000`，`mksquashfs` 无权读取，镜像内 `/usr/cache/shadow` 变成 0 字节；首次启动 `usercache-setup` 用该空文件生成 `/storage/.cache/shadow`，root 无密码条目，sshd 拒绝所有密码登录，`passwd` 修改结果也会在下次启动被空模板覆盖。
- 修复：以官方 beta109 SYSTEM 为基准重新解包；用 pseudo 定义恢复全部 11994 条路径的 uid/gid/mode（`/usr/cache/shadow` 恢复 252 字节、模式 0000；`dbus-daemon-launch-helper` 恢复 0:81、4750）。逐路径内容/权限/属主核对：除预期的 `dhdpci.ko`（103 回退）与 `boot-trace.sh`（pstore 早抓取）外，其余 11992 条与官方 beta109 完全一致。
- 登录：刷入 hotfix2 后为全新 `/storage`，SSH 默认 `root` / `coreelec`；登录后建议第一时间 `passwd` 修改并确认重启后仍生效。

```text
文件：Dune-HD-Pro-Vision-4K_1.0.1R1beta109-hotfix2-Generic.img
大小：574,619,648 bytes
SHA256：8c4f8e3a87600430d2d7ff24d32af1f84319a7393c49233d5ec7c47268f9b936
SYSTEM MD5：a9855a513c40e9a6a77e45925d2c7aa9

文件：Dune-HD-Pro-Vision-4K_1.0.1R1beta109-hotfix2-Generic.img.gz
SHA256：d52c3a06161e7a5f6a2917f4613ad4b5372d0f3c14c91b32f1bfaac4bd799c33

文件：Dune-HD-Pro-Vision-4K_1.0.1R1beta109-hotfix2.tar
SHA256：4dd7151ad8f298d93a404f017a5133e0e5663a5cd6c60a674895bf566bcb7de3
```


## 七、R266 追加门禁（2026-12-27 日志修复）

- 新增补丁：
  - `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-134-r266-bluray-iso-without-index.patch`（主修复：无 index.bdmv 时优先 `BDMV/PLAYLIST/*.mpls` 交 libbluray 按 PLAYLIST 扫描；无 mpls 则取最大 `BDMV/STREAM/*.m2ts` 构造 `udf://` 文件项交 `CDVDInputStreamFile` 直接播放）
  - `packages/multimedia/libudfread/patches/libudfread-01-case-insensitive-bdmv.patch`
  - `packages/multimedia/libbluray/patches/libbluray-69-udfread-case-insensitive-bdmv.patch`
- 源码 dry-run：Kodi 134 对 `DVDFactoryInputStream.cpp` 通过；libudfread 1.2.0、libbluray 1.5.0（含 `contrib/libudfread/src/udfread.c`）均通过。
- `scripts/smoke-test-dune`：PASS=371 FAIL=0 SKIP=113（新增 Kodi 134（含 PLAYLIST 与最大 m2ts 兜底）与 libudfread/libbluray 补丁断言；历史 Kodi 补丁数量断言 32→33 同步更新）。
- `scripts/lint.sh -v`：FAIL=0 SKIP=1（aarch64 交叉 ASan 缺工具链）。
- `scripts/audit-extra-scope.sh`：FAIL=0 SKIP=2（ant-full / aarch64-asan 依赖缺失）。
- 报告：`docs/fix/R266_log_fix_20261227.md`。
