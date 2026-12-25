# R250 复测与推送记录

- 日期：2026-12-25
- 版本：固件 `1.0.1R1beta97`（并入未构建 beta97，版本号不变）；皮肤 `2.0.0~rc174`；`script.dune-control 1.0.17`
- 变更：移除自定义「剧库」入口（Home/SkinSettings/Variables/Includes、dune-control slot 项与 30651/31874 双语字符串）；保留 Emby 总开关与补丁 102/119；SSH 偶发重连失败核查记录入 R250 文档

## 1. 两轮全量门禁（最终代码冻结后）

| 门禁 | 第 1 轮 | 第 2 轮 |
| --- | --- | --- |
| `bash scripts/smoke-test-dune` | `PASS=356 FAIL=0 SKIP=113`，RC=0 | `PASS=356 FAIL=0 SKIP=113`，RC=0 |
| `bash scripts/lint.sh` | `FAIL=0 SKIP=1`，RC=0 | `FAIL=0 SKIP=1`，RC=0 |
| `bash scripts/verify-kdk --strict` | PASS（errors=0 warnings=0 muted=0） | 同左 |
| `scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz` | 全 PASS，RC=0 | 同左 |
| `scripts/verify-skin-clean.py` | PASS（include 58、media 158、字符串 262、版本一致） | 同左 |
| `scripts/skin_button_contract.py` | PASS(78)，RC=0 | 同左 |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py` | 全部通过，RC=0 | 同左 |
| `bash tools/emby-r146/compile_check_all.sh` | SKIP（缺权威 Kodi 基线 tar/构建目录，rc=3） | 同左 |

> SKIP=113 为本机无镜像构建产物时的镜像级判据；lint SKIP=1 为本机缺 aarch64 交叉 ASan 工具链。Kodi 补丁 27 个未变；本轮改动只涉及皮肤 XML/文案、dune-control 槽位项与文档/门禁。

## 2. 专项回归

- `tools/dune-control-r242/test_emby_switch.py`：PASS（槽位恢复 10 项、无 juku/30651；Emby 开关命令与回写禁用门控仍通过；Home 63 按钮且无剧库/emby.enabled 条件；Includes 无 act3/cond3；补丁 102/119 保留；MyVideoNav keep 保留）。
- `tools/dune-r244/test_audit_today.py`：PASS（7 槽×9 候选真值表、none 全隐、影片/连续剧固定 videodb、无 1164–1170 焦点与按钮）。
- 皮肤 XML 全部 ElementTree 解析通过；双语 `msgfmt -c` 由 skin_audit 通过；皮肤死字符串门禁 PASS（删除 31874，保留 31872/31873 Emby 开关文案）。

## 3. SSH 偶发重连失败

- 核查 `dune-logs-v6.4-20261225_212949.tar.gz` 的 `journalctl.txt`：sshd 持续监听 0.0.0.0:22 与 ::22，无重启/认证失败；21:29:18 会话 reset 与内核 CPU1 soft lockup（21:29:15，__do_softirq 22s）、RCU stall（21:28:49）、解码器 reset 同刻；21:29:42 重新登录成功。
- 结论与证据已写入 `docs/fix/R250_remove_juku_entry.md`、`docs/wb-followup-R250.md` 与 beta97 发布说明；不改 sshd/端口/防火墙，根因并入内核/DTS 驱动侧 WB 排查。

## 4. 未能在本机完成

- WB 真实构建皮肤 rc174 与 dune-control 1.0.17 镜像、真机旧 `home.slotN=juku` 配置回退显示、原版剧库插件独立启动与播放；本机无 Kodi 基线 tar/构建目录，compile_check_all.sh SKIP。
- SSH 内核 CPU1 soft lockup 需 WB 在 linux-amlogic 源码/驱动侧排查。

## 5. 提交与推送

- 主提交：`ac1e0eda8c`（R250: 移除自定义剧库入口并核查 SSH 偶发重连失败（并入 beta97））。
- 推送：已推送 `origin coreelec-21-cpm`，`7f6c346b35..ac1e0eda8c  coreelec-21-cpm -> coreelec-21-cpm`。
- 本记录第 5 节由随后 docs 提交回填并推送同一分支，不改动代码与门禁文件。

## WB 实跑回填（beta97 已发布）

WB 构建机具备 Kodi 基线 tar、构建树与 aarch64 工具链，已按 `docs/wb-followup-R249.md` 干净解包重建并发布 beta97：27 补丁零 fuzz / 46/46、harness 68/0、smoke 474/0/29、lint 0/0、kdk 0/0；`.tar` SHA256 `a05ae56bf7a03a0431b79d993c30c5b122748c456423de5d65dc2ab9574544e1`，`-Generic.img.gz` SHA256 `1952dc8571515a0a469ea2cf84e1119758e251c2108e863b541fb136d3b025db`。详见 `docs/fix/BETA97_WB_BUILD_RECEIPT.md`。真机验收按回归矩阵第 31 条执行，内核 CPU1 soft lockup 仍需 WB 在 linux-amlogic 侧排查。
