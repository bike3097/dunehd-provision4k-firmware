# gitee 推送状态

## 最新状态（2026-12-09 · ✅ 海报墙格式角标已推送 Gitee）

### ✅ 1.0.1R1beta1 功能累加：海报墙格式角标
- 推送结果：`2b21395c4f..5e17ca4e04  HEAD -> coreelec-21-cpm`（快进推送，未覆盖 master）。
- 提交 `5e17ca4e04`：库列表态 ListItem.HdrType 四态角标（SDR/HDR/HLG/DV）+ 覆盖
  海报/墙/Flix/马赛克视图 + 可重放补丁 + 冒烟 113 项全 PASS。
- 推送后校验：远端 `refs/heads/coreelec-21-cpm` = `5e17ca4e04970e5d6ecae24e46107c47dde4b3ce`
  （与本地 HEAD 一致）；远端 `master` = `24180682`，未被触碰。凭据未写盘。
- 本 beta 为功能累加版，双包已覆盖上一版 beta，资料库 SHA 清单以海报角标版为准。

---

## 历史状态（2026-12-09 · ✅ R32/R33/1.0.1R1beta1 已推送 Gitee）

### ✅ 三个版本提交已推送到 Gitee `coreelec-21-cpm` 分支
- 推送结果：`6310581ca3..2b21395c4f  HEAD -> coreelec-21-cpm`（快进推送，未覆盖 master）。
- 一次性推入的提交：
  - `b05bbf2d58` / `07cd4b4c55` R32（功能入口移出皮肤 + 诚实降级 + pycache 清理）
  - `119d2f8a97` R33（SACD ISO 插件预装 + DSD/Hi-Res 核查）
  - `2b21395c4f` 1.0.1R1beta1（版本线切换 + 上游 X10.7 libbluray DV EL 修复）
- 推送后校验：`git ls-remote` 远端 `refs/heads/coreelec-21-cpm` = `2b21395c4f8f201f56ae114bc5d662ec17de9c78`，
  与本地 HEAD 一致；远端 `master` = `24180682`，未被触碰。
- 认证方式：用户提供的明文 PAT，经内联临时 credential helper 推送，**凭据未写盘**（用完即弃，
  临时 gitee remote 与 helper 均已清理）。
- 后续稳定版切换：把 `DUNE_RELEASE_TAG` 的 `1.0.1R1beta1` 改为 `1.0.1R1`、出包后按同法推送即可。

---

## 历史状态（2026-12-09 · R33 SACD 支持，源码本地已提交，Gitee 推送待令牌）

### ⏳ R33 源码已提交到本地内层仓库，尚未推 Gitee
- 内层仓库 `CoreELEC-cpm`（分支 `coreelec-21-cpm`）本地提交：
  - `119d2f8a97` R33 SACD 支持：预装 audiodecoder.sacd 21.0.1（aarch64 源码编译，WavPack DSD/DST 静态链接）+ options 推进 R33 + 冒烟第 7 节 SACD 断言（85 项全 PASS）。
- Gitee 目标：`https://gitee.com/ml1508511/blu-ray-player-system-backup.git` 的
  `refs/heads/coreelec-21-cpm`（当前远端指向 R31 `6310581ca3`，不覆盖 master）。
- 推送命令（用户提供明文 PAT 后执行，凭据不写盘）：
  ```sh
  cd CoreELEC-cpm
  git -c credential.helper='!f() { echo username=ml1508511; echo password=<PAT>; }; f' \
    push gitee HEAD:refs/heads/coreelec-21-cpm
  ```
  （若 gitee remote 已被清理，先 `git remote add gitee https://gitee.com/ml1508511/blu-ray-player-system-backup.git`）
- 阻塞原因：用户提供的令牌为脱敏文本，无法认证；系统 helper 对 Gitee 报 `could not read Username`。
  一次性待推 R32（b05bbf2d58/07cd4b4c55）+ R33（119d2f8a97）两个版本的提交。

---

## 历史状态（2026-12-09 · R32 源码本地已提交，Gitee 推送待令牌）

### ⏳ R32 源码已提交到本地内层仓库，尚未推 Gitee
- 内层仓库 `CoreELEC-cpm`（分支 `coreelec-21-cpm`）本地提交：
  - `b05bbf2d58` R32 增强功能入口从皮肤移到菜单插件 + 诚实降级（主体）
  - `07cd4b4c55` R32 cleanup：移除误提交 pycache + 补 .gitignore
- Gitee 目标：`https://gitee.com/ml1508511/blu-ray-player-system-backup.git` 的
  `refs/heads/coreelec-21-cpm`（当前远端指向 R31 `6310581ca3`，不覆盖 master）。
- 推送命令（用户提供明文 PAT 后执行，凭据不写盘）：
  ```sh
  cd CoreELEC-cpm
  git -c credential.helper='!f() { echo username=ml1508511; echo password=<PAT>; }; f' \
    push https://gitee.com/ml1508511/blu-ray-player-system-backup.git \
    HEAD:refs/heads/coreelec-21-cpm
  ```
- 受阻原因：本轮用户提供的令牌为脱敏文本，无法用于认证；系统 helper 对 gitee 返回
  `could not read Username`。未使用任何明文凭据，未改写配置。
- R32 构建产物：tar SHA `07db236b…` / img.gz SHA `77ecbe91…`，冒烟 70 项全 PASS。

## 历史状态（2026-12-07 · 源码全量入库 + 资料库老版本作废轮）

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
