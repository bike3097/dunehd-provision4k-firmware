# R272 / 虚拟环绕完善 门禁、回执检查与推送记录

- 日期：2026-12-29
- 版本基线：`1.0.1R1beta115`（HEAD `7b5903f32c`，已含 R271 提交 `d0607e3c00` 之上继续开发 R272；待 WB 构建 beta116）
- 分支：`coreelec-21-cpm`

## 一、beta115 回执单检查

核对 `docs/fix/BETA115_WB_BUILD_RECEIPT.md`：
- 回执无失败项；镜像内插件 ELF 32-bit ARM EABI5、`vsurround-ctl.sh` SHA256 `0b7b89cd...`、`vsurround-asound.conf` SHA256 `5c2ff850...` 与本地 beta115 提交一致；
- `AML-AUGESOUND.conf` 0 处 `vsurround`；`/usr/config` 仅 `vsurround.conf.sample`；`libasound`/`aplay` 1.2.11；内核/DTB/dhdpci.ko/kodi.bin 未变；
- 回执声明真机验收未执行（回归矩阵第 39/40 条待回填）；beta115 不含 R271/R272，需 WB 构建 beta116。

## 二、本轮门禁结果

| 检查 | 结果 | 说明 |
|---|---|---|
| `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | PASS | core ASan/UBSan、插件加载（S16/S32/FLOAT 2ch、1ch、6ch）、ALSA file 三格式旁路/生效、覆盖配置、控制脚本状态/拒绝/预设/重启调度、dune-control 预设菜单桩四分支 |
| `python3 tools/dune-control-r272/test_vsurround_menu.py` | PASS | xbmc 桩驱动真实 `_pick_vsurround_preset()`：开启/关闭/当前/失败；修复关闭分支 30529 格式化 `TypeError` |
| `sh scripts/smoke-test-dune` | **PASS=376 FAIL=0 SKIP=113** | 含 R269–R272 门禁、selftest v6.10 20t 正负向 mock 实际执行；SKIP=本机无 WB 镜像产物（镜像级判据） |
| `bash scripts/lint.sh -v` | **FAIL=0 SKIP=1** | Python 53、Shell、C（cppcheck/clang-tidy/ASan+UBSan）全过；kdk errors=0 warnings=0 muted=0；SKIP=aarch64 交叉 ASan 缺工具链 |
| selftest 20t mock | PASS | 正向 7 项 PASS 且 FAIL=0；负向 `/usr/config/vsurround-asound.conf` + `ALSA:default`/`channels=2` + override active → `[FAIL] 虚拟环绕刷入安全`、`[WARN] 虚拟环绕 Kodi 输出` |
| `git diff --check` | PASS | 无空白错误/冲突标记 |

## 三、关键文件 SHA256（提交前）

```text
79a10d0337e6c84290c3febd55d8682627da87d243162310b87e22e0b7ec00cf  packages/addons/script/dune-features/scripts/vsurround-ctl.sh
db0c615f3d0da941762f853b9d2dc61aace8e977ae4d484bd2920f1ae2fb0900  packages/addons/script/dune-features/scripts/dune-selftest.sh
c7b3f57ad1d331a7eb20c2128e748dc3d799d8265ba7464d5f3db1e7998ab181  packages/addons/script/dune-control/default.py
ab6e3268728260d260df6698914379ee252b8e97b4406e3b6f37b942445171ae  packages/addons/script/dune-control/resources/language/resource.language.zh_cn/strings.po
392c8ca7c9f8ab4dca2e9d7f33b03f232364925c46c54d8bc8eeff33ff228816  packages/addons/script/dune-control/resources/language/resource.language.en_gb/strings.po
eb42cb95dbd54f9b278e5f260b5d8b1d5a035b6aedf67d325b0419fa4efb08a3  packages/audio/alsa-plugins-vsurround/config/vsurround.conf.sample
fd1c3b035b9269ea870dc6677f6bd7ff3893fc1234f4e496ade10389bd50667c  tools/dune-control-r272/test_vsurround_menu.py
d351a7da2aae609c0cca8c0345d9664fc4184ef7076e36062f108c5e55c5ee30  packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh
61d79e246e89635d16f705db364a639363f095ad4d70e9320e18453e20e3d73c  scripts/smoke-test-dune
```

## 四、交付与 WB 移交

- 修复/完善文档：`docs/fix/R272_virtual_surround_ux_selftest.md`（当前问题、根因定位、ADR、实现、验证、真机待测项）
- WB 构建交接单：`docs/wb-followup-R272.md`（目标 beta116，重编 `alsa-plugins-vsurround`、`dune-features`、`dune-control`；产物必检项、真机验收清单）
- 当前遗留（需 WB/真机闭环）：beta116 构建与回执；真机默认启动安全（第 39 条）、虚拟环绕开关/预设听感/关闭恢复/多声道透传/稳定性（第 40 条）；若真机 `audiooutput.channels=2` 但实际仅输出 2.0 导致 R272 拒绝开启，按 ADR 撤销条件回传 `guisettings.xml`/`kodi.log`/`vsurround-ctl.sh status` 后调整。
