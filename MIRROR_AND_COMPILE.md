# 国内镜像替换 + 全量编译 + 一致性核对（2026-12-05）

> 方法：系统化定位（先取证后动，逐问题最小复现）+ 编程专家（全量备份、可回滚、不改工作仓库）

---

## 1. 国内镜像替换（已完成）

### 取证
- md 文件 GitHub 链接 9 处；`package.mk` 中 GitHub 下载 URL 472 个（共 487 文件）
- 镜像可用性实测：

| 镜像 | git clone | archive 下载 |
|------|-----------|--------------|
| ghfast.top | ✅ HTTP 200 | ✅ 200 + gzip |
| gh-proxy.com | ❌ 405 | ✅ |
| hub.gitmirror.com | ❌ 超时 | ❌ |

→ 选 **ghfast.top**（两种链接都可用）

### 执行
- 脚本 `scripts/use-cn-mirror.sh --dry-run/--apply/--restore`
- 替换 **492 文件 / 834 处**：`https://github.com/` → `https://ghfast.top/https://github.com/`
- 仅改 GitHub 前缀；xorg/gnu/pythonhosted 等国内可达源不动
- 备份 `backup/mirror-bak/`（492 文件 + manifest，可回滚）

### 验证
| 项 | 结果 |
|----|------|
| md 真直连残留（排除镜像URL内子串）| 0 |
| package.mk 真直连残留 | 0 |
| 二次嵌套（镜像套镜像）| 0 |
| **编译实证** | texturecache.py 走 ghfast.top 下载 HTTP 200，checksum 通过 ✅ |

---

## 2. 全量编译

借鉴 CoreELEC Wiki（build_ce）+ 社区文档，官方命令：
```sh
DEVICE=Amlogic-ng PROJECT=Amlogic-ce ARCH=arm make image
```

### 环境准备（逐问题最小修复）
| # | 问题 | 修复 |
|---|------|------|
| 1 | root 禁止编译（`config/options:1-3`）| 建 `builder` 非 root 用户，隔离副本 `/home/builder/build-coreelec` 编译（不污染工作仓库）|
| 2 | checkdeps 缺 11 包（java/JSON/rdfind/yapp/gperf/xsltproc/gawk/zstd/XML-parser/lsdiff/lzop）| apt 安装 |
| 3 | `git rev-parse HEAD` 失败（嵌套 git 已解除）| 隔离副本恢复上游 .git（HEAD 976e9a6）|
| 4 | `${BUILD}/BUILD_FILENAME: ambiguous redirect`（DISTRONAME="Dune HD" 含空格）| **仅隔离副本**临时改 `DuneHD`（无空格）；工作仓库保留原名 |
| 5 | 沙箱重启把 `cmake.o` 杀成 0 字节，增量构建跳过重编致链接符号全 undefined | 删 cmake 构建目录 + stamp，从校验和匹配的源 tar 重编 |
| 6 | `fakeroot 1.37.2` 上游版本号错误（Debian 从未发布该版本）| 改 `1.37.1.1` + 更新 SHA256 + 阿里云 Debian 镜像（**已同步主仓库**）|
| 7 | `libpng` SourceForge 源不可达 | 换阿里云 Debian 源 `orig.tar.gz` + 更新 SHA256（**已同步主仓库**）|
| 8 | `netbase` Debian 主站源不可达 | 换阿里云 Debian 镜像（**已同步主仓库**）|

> 第 6-8 项是源码级修复，已写入主仓库 package.mk，备份在 `backup/debian-mirror-bak/`。

### 第一轮编译结果
- 日志：`cache/build-round1.log`、`cache/build-round1-resume{,2,3,4}.log`，障碍记录 `cache/build-obstacles.txt`
- 进度：越过全部前置检查，进入 359 步并行构建，最高到 **53/359**（cmake/fakeroot/libpng 均已修复通过）
- 中断点：`giflib:host`（第 53 步）——SourceForge 下载源不可达
- 镜像生效实证见第 1 节

### 系统性障碍：境外源不可达（沙箱网络限制）
预检待构建包下载源分布：**13 个 SourceForge + 4 个 Debian 主站 + 118 个其他境外源**。

通用下载代理层方案经实测**技术不可行**——核心矛盾是 SHA256 校验要求镜像返回**字节完全一致**的原文件：

| 代理通道 | 实测结果 |
|----------|----------|
| `ghfast.top` | 仅代理 GitHub，SourceForge 返回 `Invalid input`（14B）|
| `gh-proxy.com` | 返回 Cloudflare 404 HTML，非文件 |
| `downloads/jaist/photon/netix.dl.sourceforge.net` | 全部 0B 或重定向页 |
| 阿里云 Debian 镜像 | 仅覆盖部分包且版本常不匹配（swig 无 4.4.1、pcre 无 8.45）|
| ghfast.top + GitHub archive | 能下（soxr/swig），但 tarball 内容与 SourceForge 原包不同，hash 对不上 |

结论：libpng/fakeroot 能修是因 Debian 镜像恰有完全匹配版本，属个案不可推广。继续硬编需数十次"失败→找源→改 hash→重启"，且相当部分包找不到字节一致的替代源。**完整编译改由本地正常网络环境执行。**

---

## 3. 功能与界面一致性核对（已完成）

详见 `FINAL_CONSISTENCY_REPORT.md`。摘要：
- 界面：9 主导航 / 824 图标 / 双语 104 条 / 44 键键盘 / 15 项 OSD / 遥控器焦点链——全部 1:1 对齐
- 功能：BD-J / DV FEL / VS10 / 硬解 / 海报墙 / HDR-DV 设置——源码就绪
- 差异仅设计裁剪（IPTV/Torrent/Android TV 双系统）+ 待实机项

---

## 4. 本地全量编译指引（在正常网络环境执行）

功能一致性核对已完成（第 3 节），源码层面的修复已就绪。完整固件编译请在有正常境外网络（可访问 SourceForge / Debian 主站 / GitHub）的 Linux 机器上执行。

```sh
# 1. 装构建依赖（Ubuntu/Debian）
sudo apt-get install build-essential git python3 make gcc g++ patch \
  wget curl unzip xz-utils cpio bc bison flex gawk zip \
  libncurses-dev zlib1g-dev fakeroot default-jre \
  libjson-perl libxml-parser-perl libparse-yapp-perl \
  rdfind gperf xsltproc zstd patchutils lzop

# 2. 必须用非 root 用户（CoreELEC 官方不支持 root 编译）
#    若本机 DISTRONAME 含空格，构建脚本会报 ambiguous redirect；
#    源码已保留 "Dune HD" 品牌名，编译时可临时改 DISTRONAME="DuneHD"
#    （仅影响构建目录名，不影响固件功能），编完再改回。

# 3. 编译
cd CoreELEC-cpm
DEVICE=Amlogic-ng PROJECT=Amlogic-ce ARCH=arm make image

# 4. 产物：target/ 目录下的 .img.gz 固件镜像
```

**已就绪的源码修复**（本仓库已包含，无需重复处理）：
- 全部 GitHub 下载链接已走 ghfast.top 镜像（无正常网络时仍生效；有正常网络可 `scripts/use-cn-mirror.sh --restore` 还原官方源）
- fakeroot / libpng / netbase 的 package.mk 已修正版本号与可达源

**待验证项**（沙箱无实机，需编译后实测）：FEL 测试片、WiFi/BT/以太网、VS10 节点写入、BD-J、logo/字体、物理遥控器键值、OSD 唤出。
