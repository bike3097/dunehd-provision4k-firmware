# R295 检查与推送记录

- 日期：2027-01-02
- 基线：`a9f89f730a`（beta127，含 R294）
- 分支：`coreelec-21-cpm`

## 修复内容

- 根因：beta127 真机 `kodi.log` 中 `CCurlFile::Open - <http://192.168.1.15:3911/ http://[FE80::...]:3911/ ...> Failed with code 0` 来自局域网 HP 打印机对 Kodi 21.3 SMB/WS-Discovery 监听的 `ProbeMatches`；打印机 `wsd:XAddrs` 为空格分隔的 4 个传输地址，Kodi 21.3 `SMBWSDiscoveryListener.cpp` 未拆分 `XAddrs` 就整串传给 `CCurlFile::Post()`，被 libcurl 判 `CURLE_URL_MALFORMAT(3)`，且未按 `Types` 过滤非 `Computer` 设备。
- 新增第 39 个 Kodi 补丁 `kodi-140-r295-wsd-xaddrs-computer-filter.patch`：`HasComputerType()` 按 Types 的 QName 本地名过滤打印机/扫描仪；`SelectIPv4XAddr()` 用 Kodi 公共 `CURL` 类拆分并选择首个 IPv4 HTTP(S) XAddr；无可用 IPv4 地址或元数据确认非 Computer 时不入库。
- 门禁与文档：`compile_check_all.sh`、`scripts/smoke-test-dune`、`tools/kodi-r243/test_volume_curve.py` 补丁计数 38→39，新增 R295 专项 smoke 门禁；新增 `docs/fix/R295_wsd_xaddrs_multi_url_printer_filter.md`、`docs/wb-followup-R295.md`。

## 检查结果（最终复测）

- 补丁零 fuzz：`patch -p1 --fuzz=0 --dry-run --batch < kodi-140-r295-wsd-xaddrs-computer-filter.patch`（Kodi 21.3 Omega 源码树）通过，`PATCH_RC=0`。
- C++ 语法/告警：修改后的 `SMBWSDiscoveryListener.cpp` 用 Kodi 21.3 头与依赖头执行 `g++ -std=c++17 -Wall -Wextra -Werror -fsyntax-only`，输出 0 行，`GXX_RC=0`（0 警告 0 错误）。
- `bash scripts/lint.sh -v`：**FAIL=0 SKIP=1**（唯一 SKIP 为本机未安装 `aarch64-linux-gnu-gcc/qemu-aarch64`）；Python py_compile/pyflakes/flake8/pylint/black/mypy、Shell bash/dash/shellcheck、C cppcheck/clang-tidy/ASan+UBSan、vsurround cppcheck/clang-tidy/host ASan+UBSan、kdk 3.4.0（errors=0 warnings=0 muted=0）全部通过。
- `bash scripts/verify-kdk --strict`：PASS，`errors=0 warnings=0 muted=0`。
- `bash scripts/audit-extra-scope.sh`：**FAIL=0 SKIP=3**（filteredmovies-source、python-ruff-FE9、xml-scope 通过；ant-full、dtb-consistency、aarch64-asan 因本机依赖缺失 SKIP，沿用项目脚本判定）。
- `bash scripts/smoke-test-dune`：**PASS=396 FAIL=0 SKIP=113**（113 条为无镜像构建产物时的镜像级判据 SKIP）；R295 `WS-Discovery XAddrs/computer filter assertions OK` 通过。
- `bash -n scripts/smoke-test-dune`、`git diff --check`：通过。
- 未运行完整 Kodi 交叉编译（VM 无权威 Kodi 基线 tar 与构建目录，按流程由 WB 构建机 `compile_check_all.sh` 验证 39 补丁全量编译）；未改真机运行文件，beta127 上旧 `kodi.bin` 仍会复现该日志，需 WB 重编 `kodi.bin` 后随下一版真机复测。

## 推送记录

- 主提交：`f4ca659b64`（R295 补丁、门禁脚本 3 个、文档 3 份，7 文件，+361/-48）。
- 已推送 `origin/coreelec-21-cpm`：`a9f89f730a..f4ca659b64`；`git ls-remote --heads origin coreelec-21-cpm` 返回 `f4ca659b64f81eadff898972464ae4e78e210ff6 refs/heads/coreelec-21-cpm`。
- 本检查日志回填提交后再次推送；远端最终 HEAD 以 `git ls-remote` 与 `git fetch origin` 后远端树包含 `docs/fix/R295_checks_push_log.md`、`kodi-140-r295-wsd-xaddrs-computer-filter.patch` 为准。
