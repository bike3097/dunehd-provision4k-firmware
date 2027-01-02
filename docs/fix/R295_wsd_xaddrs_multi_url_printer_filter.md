# R295：WS-Discovery 多地址 XAddrs 解析与非计算机设备过滤（修复 `kodi.log` 中 `192.168.1.15:3911` 非法 URL 报错）

## 现象（1.0.1R1beta127 真机，2027-01-02）

真机 `kodi.log` 每次启动约 12 秒后出现两条连续 error（线程 `T:4826`，15:39:08.014）：

```text
CCurlFile::CReadState::FillBuffer - (0x2ac4c10) Failed: URL using bad/illegal format or missing URL(3)
CCurlFile::Open - <http://192.168.1.15:3911/ http://[FE80::4AEA:62FF:FE17:77EE]:3911/ http://[240E:3AE:172:5C50:4AEA:62FF:FE17:77EE]:3911/ http://[240E:3AE:172:5C50::1]:3911/ > Failed with code 0:
```

`192.168.1.15` 不是盒子自身（`eth0 192.168.1.12`，MAC `34:85:11:43:E2:59`），而是局域网内一台 HP 网络打印机（MAC `48-ea-62-17-77-ee`，EUI-64 对应报错中的 `4AEA:62FF:FE17:77EE`）。真机与源码/配置中均无 `3911` 静态地址，局域网侧抓包确认来源如下：

- 从同网段向 `239.255.255.250:3702` 发送 WS-Discovery Probe（`Types=wsdp:Device`）后，打印机 `192.168.1.15` 返回的 `ProbeMatches` 中 `wsd:Types` 为 `wsdp:Device wprt:PrintDeviceType wscn:ScanDeviceType hpd:hpDevice`（不含 `Computer`），`wsd:XAddrs` 原文与日志中四段 URL 完全一致（IPv4 + 链路本地 IPv6 + 全局 IPv6 + 另一 IPv6，空格分隔）；
- 同网段盒子自身 `192.168.1.12` 返回 `Types= wsdp:Device pub:Computer`、单个 IPv4 `XAddrs`，正常。

## 根因

`kodi.log` 启动时调用 `CWSDiscoveryListenerUDP::Start()`（`xbmc/platform/posix/filesystem/SMBWSDiscoveryListener.cpp`）开始 WS-Discovery，用于 SMB 网络服务器发现（`services.wsddiscovery`）。Kodi 21.3 原实现存在三处问题：

1. **把整个 `wsd:XAddrs` 原文当单个 URL 传给 `CCurlFile`**
   - `ParseBuffer()` 直接把 `wsd:XAddrs` 文本存入 `info.xaddrs`；提取主机时只按第一个 `://` 后截取到 `:`/`/`，虽然得到了 `192.168.1.15`，但未截掉后面以空格分隔的其余 URL；
   - `UnicastGet()` 调用 `file.Post(info.xaddrs, msg, html)`，libcurl 收到带空格的“四段 URL 字符串”返回 `CURLE_URL_MALFORMAT(3)`；
   - `CCurlFile::CReadState::FillBuffer` 与 `CCurlFile::Open` 连续打两条 `error`。WS-Discovery 规范允许 `XAddrs` 是空白分隔的多个传输地址，这是 Kodi 21.3 既有缺陷，并非本固件新增补丁引入。
2. **未过滤非计算机设备**
   - `probe_body` 探测的是 `wsdp:Device`，打印机、扫描仪也会应答；原代码只要收到 `Hello`/`ProbeMatches`/`ResolveMatches` 就直接 `UnicastGet()` 并加入 `m_vecWSDInfo`；
   - `GetServerList()` 在 `computer` 为空时会回退把 `xaddrs_host` 作为 `smb://192.168.1.15/` 列出，导致打印机被当成 SMB 服务器探测。
3. **未确认元数据就入库**
   - `UnicastGet()` 返回后无论是否拿到 `<pub:Computer>`，都会 `m_vecWSDInfo.emplace_back(info)`，非计算机设备会永久留在发现列表。

新版本 Kodi master 已把 WS-Discovery 重构为 `SMBWSDiscoveryUtils`（`SelectXAddr` / `IsComputer` / `FindComputer` 等）解决同类问题；本固件 Kodi 21.3 尚无该重构，本轮以最小单文件补丁移植等价修复。

## 修复

新增第 39 个 Kodi 内置补丁 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-140-r295-wsd-xaddrs-computer-filter.patch`，仅修改 `xbmc/platform/posix/filesystem/SMBWSDiscoveryListener.cpp`：

1. **解析多地址 `XAddrs`，只取一个可用的 IPv4 HTTP(S) URL**
   - 新增匿名命名空间辅助 `SelectIPv4XAddr(xaddrs, host)`：用 `std::istringstream` 按任意空白拆分 `XAddrs`，对每个候选复用 Kodi 公共 `CURL` 类解析（`URL.h`），要求协议为 `http`/`https`、主机非空且 `inet_pton(AF_INET, ...)` 合法；选中第一个后把**单个 URL** 写回 `info.xaddrs`，主机写回 `info.xaddrs_host`，不再手工截取字符串。
   - 若 `XAddrs` 没有任何 IPv4 HTTP(S) 地址（例如纯 IPv6 设备），记录 debug 日志并丢弃该消息，不再把非法 URL 交给 `CCurlFile`。
   - 该监听器本身是 `AF_INET` UDP socket，`UnicastGet()` 也要求 IPv4 主机，因此跳过 IPv6 条目与现有能力一致。
2. **按 Types 过滤非计算机设备**
   - 新增 `HasComputerType(types)`：按空白拆分 `types`，取每个 QName 最后一个 `:` 后的本地名，判断是否存在 `Computer`（兼容不同命名空间前缀）；
   - `ParseBuffer()` 在 `action != Bye` 且 `types` 非空、不含 `Computer` 时直接忽略该设备（HP 打印机的 `wprt:PrintDeviceType / wscn:ScanDeviceType / hpd:hpDevice` 在此被过滤，不再发起任何 HTTP POST）；
   - 对 `ResolveMatches` 等 `types` 为空的设备仍放行，由元数据查询确认。
3. **元数据确认后再入库**
   - `UnicastGet()` 之后若 `info.computer` 为空且 `types` 不含 `Computer`，记录 debug 日志并丢弃，不加入 `m_vecWSDInfo`；
   - 若设备 `types` 明确含 `Computer` 但元数据请求暂时失败，仍按 `xaddrs_host` 入库，保持 SMB 列表可见（与原行为及 Kodi master 的 `metadata_failed` 口径一致）。

补丁为纯 C++17（不使用 `std::ranges` / `string_view::starts_with` 等 C++20 接口），已用 `g++ -std=c++17 -Wall -Wextra -Werror -fsyntax-only`（Kodi 21.3 头文件 + fmt/spdlog/rapidjson/tinyxml 依赖头）检查修改后的文件 0 警告 0 错误。

## 门禁

- `tools/emby-r146/compile_check_all.sh`：新增 `P_R295`，补丁总数 38→39，登记第 39 个补丁的零 fuzz 应用与 `--patch "$P_R295"` 编译检查，文案更新为「三十九个内置补丁」。
- `scripts/smoke-test-dune`：全部补丁计数断言 38→39，更新「三十九补丁全量编译检查」文案，并新增 R295 专项门禁（补丁文件存在与关键实现 token、`compile_check_all.sh` 登记与顺序、R295 文档与 WB 交接单关键内容）。
- `tools/kodi-r243/test_volume_curve.py`：补丁总数文案同步为 39。
- 本地验证：补丁在 Kodi 21.3 Omega 源码树 `patch -p1 --fuzz=0 --dry-run` 通过；修改后文件 `g++` 语法检查 0 告警；`bash scripts/smoke-test-dune`（VM 无镜像构建产物，镜像级判据按设计 SKIP）R295 门禁通过；`bash scripts/lint.sh -v` 全绿（本轮不改 Python/Shell/C 源文件，仅改补丁与门禁脚本）。

## 验证边界与下一版验收

- 本轮仅修改 Kodi C++ 补丁与门禁/文档，**未修改设备运行文件**；beta127 运行中的 `kodi.bin` 仍是旧代码，需要 WB 拉取源码并重编 `kodi.bin` 打包为下一版（beta128）后在真机复测。
- 真机验收要点：
  1. `kodi.log` 启动后不再出现 `192.168.1.15:3911`、`CCurlFile::Open` 非法 URL 或 `URL using bad/illegal format or missing URL(3)`；
  2. Kodi 文件源「浏览 Windows 网络 (SMB)」/ 添加视频源不应把打印机列出为 SMB 服务器；
  3. 局域网 Windows 主机在 SMB 浏览中仍可被发现（`pub:Computer` 设备经 `UnicastGet` 获取 `<pub:Computer>` 正常入库）；
  4. 原有网络/播放/IPTV 功能回归无变化（本补丁仅触及 WS-Discovery 监听线程，不涉及播放器、PVR、皮肤或其他 Kodi 补丁）。
