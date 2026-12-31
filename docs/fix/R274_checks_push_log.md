# R274 检查与推送记录

- 分支：`coreelec-21-cpm`，基线 `ddeb58dfbd`（beta117 release）
- 改动文件：
  - `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`（恢复 103.20.56.42，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`）
  - `projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml/package.mk`
  - `packages/addons/script/dune-features/scripts/dune-selftest.sh`（v6.10 → v6.11）
  - `scripts/smoke-test-dune`
  - `docs/fix/R274_beta117_bootloop_dhd101_firmware_download.md`
  - `docs/fix/R274_checks_push_log.md`
  - `docs/wb-followup-R274.md`

## 本地验证

| 检查 | 结果 |
|---|---|
| `sha256sum .../ap6xxx-aml/dhdpci.ko` | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`（3,009,968 B） |
| `sh -n dune-selftest.sh` | PASS |
| `sh -n scripts/smoke-test-dune` / `bash -n` | PASS |
| selftest v6.11 正例 mock（103 已知符号告警 + 单次 `__local_bh_enable_ip` WARNING） | `FAIL=0`，`[PASS] R274 DHD 启动优先回退` |
| selftest v6.11 负例 mock（额外真实 WARNING） | `[FAIL] 内核崩溃信号` |
| selftest v6.11 负例 mock（101 运行态残留） | `[FAIL] R261 DHD 驱动匹配` |
| `sh scripts/smoke-test-dune` | `PASS=378 FAIL=0 SKIP=113`（含 R274 正负 mock 门禁） |
| `bash scripts/lint.sh -v` | `FAIL=0 SKIP=1`（交叉 aarch64 ASan 工具缺失跳过；shellcheck 全过） |
| `git diff --check` | 无空白错误 |
| 真机 | 未执行，待 WB 构建 `1.0.1R1beta118` 后验收 |

## 说明

- beta117 新 `live-*.log` 将失败点锁定在 DHD 101 源码模块固件下载阶段；本轮恢复 beta105/hotfix2 真机验证可进桌面的 103.20.56.42 预编译模块，并阻止 `ap6xxx-aml` 安装阶段把 101 `dhdpci.ko` 装入镜像。
- 103 模块已知副作用：版本符号告警（约 133~272 行）与单次 `__local_bh_enable_ip` WARNING，非致命；selftest v6.11 仅在运行态确认 103 版本时按有界规则归类，其它崩溃信号仍 FAIL。
- 未改内核/DTB/Kodi/ALSA/虚拟环绕；需 WB 构建 `1.0.1R1beta118` 并按 `docs/wb-followup-R274.md` 逐项核对镜像内 `dhdpci.ko` 哈希。
