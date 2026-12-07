# gitee 推送状态

## 当前状态（2026-12-07 · dovi.ko/dovi5.ko 逆向优化轮）

- 本地分支：`master`，**领先远程 5 个提交**，无冲突。
- 5 个待推送提交：
  1. `1927a50` 4Pro 固件逆向裁决（VS10 节点对齐 / 移除 VXP-ESS 入口 / 新增 usb_vfd）
  2. `d0fb1b8` docs 更新推送状态
  3. `3e7ef37` 4Pro 分层取证 + AI PQ 画质移植（REA 反编译 Dune 档位语义）
  4. `0027361` docs 更新推送状态
  5. `8448ecd` dovi.ko/dovi5.ko 逆向优化（修复 patcher 四 bug + 内置 blob 实现 DV 开箱即用）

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

## 本轮交付（不依赖 git）

- 刷机包：`CoreELEC-cpm/target/DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261207144558-Generic.img.gz`（263M，SHA256 `61471e62...5d047`）
- 资料库镜像：https://www.workbuddy.cn/space/d/PbpqRuzyMy4wuOOGZ3zNva
- 资料库报告：https://www.workbuddy.cn/space/d/tPUrRekNZVdBUDITlyczFU
