# gitee 推送状态

## 当前状态（2026-12-07 · 源码全量入库 + 资料库老版本作废轮）

### ✅ gitee 推送已完成（2026-12-07 15:10）
- 远端：`https://gitee.com/ml1508511/blu-ray-player-system-backup.git`
- 分支 `master`：`e8bcc27..f4f3ec3` 推送成功
- 本地 HEAD 与远端 `refs/heads/master` 均为 `f4f3ec305d2e1846d27a327d341322dce88bb4f0`，状态 `## master...origin/master`（无领先/落后）
- 凭据通过内联临时 helper 传入，未写入任何配置文件

### 源码仓库（CoreELEC-cpm，分支 `coreelec-21-cpm`）
- 已提交：`8d2624c` Aurora4Pro R10: 内置 DV blob 开箱即用 + 4Pro 逆向裁决 + 源码全量入库
- 工作区：干净
- 关键入库：`dovi5-blob.ko`（强制入库）、真实 `KEYDB.cfg`（64M/190846 条）、`skin.dunehd`、`script.dune-settings`、`guisettings.xml`（8080）、自愈脚本、DV patcher
- `cache/` 本地调试证据已加入 `.gitignore`，不入库

### 报告仓库（外层 blu-ray-player-system-backup，分支 `master`）
- 本地领先远程 **6 个提交**，无冲突：
  1. `1927a50` 4Pro 固件逆向裁决（VS10 节点对齐 / 移除 VXP-ESS 入口 / 新增 usb_vfd）
  2. `d0fb1b8` docs 更新推送状态
  3. `3e7ef37` 4Pro 分层取证 + AI PQ 画质移植（REA 反编译 Dune 档位语义）
  4. `0027361` docs 更新推送状态
  5. `8448ecd` dovi.ko/dovi5.ko 逆向优化（修复 patcher 四 bug + 内置 blob 实现 DV 开箱即用）
  6. `f5c33c8` docs 更新推送状态

## 推送受阻原因

- 默认 credential helper 代理对 gitee 返回 404；
- 禁用 helper 后 `git push` 报 `could not read Username for 'https://gitee.com'`（无缓存 PAT）；
- `fetch`（公开读）无需认证可成功，`push`（写）需要 PAT。

## 解决方式（按历史惯例）

用户提供 gitee PAT（用户名一般为 `ml1508511`）后，使用**内联临时 credential helper** 推送，凭据不写盘：

```sh
cd /workspace/blu-ray-player-system-backup
git -c credential.helper='!f() { echo username=ml1508511; echo password=<PAT>; }; f' push origin master
```

推送后用 `git -c credential.helper= ls-remote origin refs/heads/master` 与本地 `git rev-parse HEAD` 比对确认一致。

## 资料库老版本处理（本轮已完成）

固件文件夹 `HPdWgV7JFX82XxY4qBIKuR` 现有 6 个刷机包，已标记 **5 个老版本已作废**，保留 1 个最新版：

| 状态 | 固件包 |
|------|--------|
| 【已作废】 | R10_20261207122352-Generic.img.gz |
| 【已作废】 | 裁剪版-保留8080远程控制-20261207.img.gz |
| 【已作废】 | 未开发功能补齐版-设备指纹VXP-ESS-20261207.img.gz |
| 【已作废】 | 4Pro逆向校准版-VS10节点对齐-移除VXP-ESS-usbVFD-20261207.img.gz |
| 【已作废】 | 4Pro逆向移植版-AIPQ画质引擎-VS10校准-20261207.img.gz |
| ✅ 有效 | 4Pro-DV开箱即用版-内置dovi5-patcher修复-20261207.img.gz |

8 个历史报告文档保留作为取证记录，不作废。

## 本轮交付（不依赖 git）

- 刷机包：`CoreELEC-cpm/target/DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261207144558-Generic.img.gz`（263M，SHA256 `61471e62...5d047`）
- 资料库镜像（有效版）：https://www.workbuddy.cn/space/d/PbpqRuzyMy4wuOOGZ3zNva
- 资料库报告：https://www.workbuddy.cn/space/d/tPUrRekNZVdBUDITlyczFU
