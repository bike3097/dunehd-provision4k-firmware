# WB 交接单：R295 WS-Discovery 多地址 XAddrs 解析与非计算机设备过滤（源码提交，随下一版构建纳入）

- 基线：`coreelec-21-cpm` `a9f89f730a`（`1.0.1R1beta127`，含 R294 测试）
- 日期：2027-01-02
- 说明：修复 beta127 真机 `kodi.log` 每次启动出现的 `CCurlFile::Open - <http://192.168.1.15:3911/ http://[...]:3911/ ...> Failed with code 0` 非法 URL 报错；`192.168.1.15` 经抓包确认为局域网 HP 打印机的 WS-Discovery `ProbeMatches`（`XAddrs` 为 4 段空格分隔 URL，`Types` 不含 `Computer`），Kodi 21.3 原代码把整串 `XAddrs` 传给 `CCurlFile::Post` 导致 `CURLE_URL_MALFORMAT(3)`。

## 改动范围

1. 新增第 39 个 Kodi 内置补丁 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-140-r295-wsd-xaddrs-computer-filter.patch`，仅修改 `xbmc/platform/posix/filesystem/SMBWSDiscoveryListener.cpp`：
   - 新增 `SelectIPv4XAddr()`：按空白拆分 `wsd:XAddrs`，用 Kodi 公共 `CURL` 类解析并选取第一个 IPv4 HTTP(S) URL，只把单个 URL 写入 `info.xaddrs`；无可用 IPv4 URL 时丢弃并记 debug 日志；
   - 新增 `HasComputerType()`：按 Types 中 QName 本地名判断是否含 `Computer`；`ProbeMatches`/`Hello` 中 Types 非空且不含 Computer 的设备（打印机/扫描仪）直接忽略，不再发起 WS-Transfer POST；
   - `UnicastGet()` 后若 `computer` 为空且 Types 不含 Computer 则不入库；Types 含 Computer 但元数据暂时失败的设备仍按 `xaddrs_host` 保留。
2. `tools/emby-r146/compile_check_all.sh`：新增 `P_R295` 变量/存在性检查/零 fuzz 应用/`--patch "$P_R295"`，补丁总数 38→39，文案更新为「三十九个内置补丁」「三十九补丁全量编译检查」。
3. `scripts/smoke-test-dune`：全部补丁计数断言 38→39，更新文案，新增 R295 专项门禁。
4. `tools/kodi-r243/test_volume_curve.py`：补丁总数文案同步 39。
5. 文档：`docs/fix/R295_wsd_xaddrs_multi_url_printer_filter.md`（根因/修复/抓包证据/验证边界）。

## 下一版构建要求

- 拉取 `coreelec-21-cpm` 最新提交；**必须重新编译 `kodi.bin`**（新增 C++ 补丁，39 个 Kodi 补丁），随下一版（beta128）打包；皮肤/插件/内核/DTB/ALSA/虚拟环绕/`dune-selftest` 均不变。
- 在 WB 构建机实跑 `bash tools/emby-r146/compile_check_all.sh`：应覆盖 39 个补丁零 fuzz 应用，`SMBWSDiscoveryListener.cpp` 使用真实交叉 flags 编译 0 错误 0 警告；如 `compile_check.py` 未自动识别本文件的编译单元，请确认补丁路径已传入 `--patch "$P_R295"`。
- 本地 VM 已完成：补丁在 `xbmc-21.3-Omega` 源码树 `patch -p1 --fuzz=0 --dry-run` 通过；用 Kodi 21.3 头与依赖头执行 `g++ -std=c++17 -Wall -Wextra -Werror -fsyntax-only` 修改后文件通过（0 警告 0 错误）；`bash scripts/lint.sh -v` 与 `bash scripts/smoke-test-dune` 通过（VM 无镜像产物，镜像级判据 SKIP）。

## 真机验收（beta128 构建后）

1. 重启进入 Kodi 桌面后查看 `/storage/.kodi/temp/kodi.log`：启动约 12 秒处不再出现 `CCurlFile::Open - <http://192.168.1.15:3911/ ...>`、`URL using bad/illegal format or missing URL(3)`；全日志 `grep -E '192\.168\.1\.15|3911|CURLE_URL|bad/illegal format'` 无命中。
2. 文件源浏览 SMB 网络列表：不应出现打印机 `192.168.1.15`；局域网 Windows 主机（`pub:Computer`）仍可发现并正常进入共享。
3. 常规回归：本地/Emby/ISO 播放、IPTV 直播切台/数字键、设置入口、重启无新增 error/warning；App（DuneRemote）本轮不测。
