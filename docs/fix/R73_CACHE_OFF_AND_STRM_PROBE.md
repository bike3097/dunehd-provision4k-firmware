# R73 关闭 Kodi 播放缓存 + strm/302/ISO 起播探针

对应版本：R73　日期：2026-12-14　范围：Kodi 默认配置（Amlogic-ng）+ 新增诊断脚本

## 一、诉求

> 禁用缓存功能哦，国内用不上，或者直接开发支持 strm302 播放 iso 也可以。

两件事：① 出厂就关掉 Kodi 的播放缓存；② 或者干脆把 strm→302→ISO 这条路做通。

## 二、关缓存是对的，但理由和"国内用不上"不一样

查日志时发现一个前置事实：**这台设备上跑着 `vfs.stream.fast`（FastVFS），它自己就有一套完整缓冲**。

证据来自 `kodi_vfs问题摘录.log`（从 11 MB 的 kodi.log 里筛出的 43,396 条 vfs 相关行）：

| 现象 | 原文计数 |
|---|---|
| 环形缓冲主动丢块 | 205 条，每条丢 2,097,152 B，累计约 **410 MiB** |
| 分块 LRU 写入 | `wrote LRU Block#2090`、`Block#42971` 等，6,000+ 条 `LRU hit` |
| ISO 尾部预取 | `ISO tail prefetch succeeded, wrote LRU Block#...` |
| UDF 目录展开 | `GetDirectory udf://` 单次 **16 秒** |

也就是说：**两层缓存是串联的**——Kodi 的 `CFileCache` 先把数据整块吞进来，FastVFS 再从里面按 2MB 分块发出去。起播时两层的首次填充时间相加，这正是之前判断的"双重排队"，现在有了原文级证据。

所以关掉 Kodi 这一层是有依据的：**缓冲职责应该由 FastVFS 单独承担，而不是两家各玩一套**。这不是"国内用不上"，而是"这台上重复了"。

## 三、改动

`devices/Amlogic-ng/kodi/guisettings.xml` 新增：

```xml
<filecache>
  <setting id="filecache.buffermode" value="3" />
</filecache>
```

`buffermode=3` = **No buffer**（Kodi 21 语义：0=所有 internet、1=所有文件系统、2=仅真 http 流、3=不缓冲）。

旁证：实机 `guisettings.xml` 里 `filecache.buffermode` 本来就是 `3`，且**不带** `default="true"`——说明这台机器早就跑在"不缓冲"下，ISO/strm 播放一直正常。本轮只是把它变成出厂默认。

**代价必须说清**：关掉后 Kodi 对普通 http 流不再预读。若某个片源没走 FastVFS、又是高码率 4K，WiFi 抖动时容易卡。回退方式：把 `3` 改成 `1`（缓冲全部）或 `2`（只缓冲 http 流），改完重新选片即生效，不用重启 Kodi。

## 四、strm302 播 ISO：其实已经支持了

这是本轮最重要的一个纠正。`vfs.stream.fast` 的日志里明确有：

```
FastVFS: Media type from URL ext=iso, is_iso=1
FastVFS: ISO tail prefetch succeeded, wrote LRU Block#2090 (1097695 bytes)
FastVFS: Stat ISO internal probe miss/found ...
```

**ISO over 302 是通的**，FastVFS 专门做了 ISO 尾部预取（ISO 的目录结构通常落在文件末尾附近，必须先取尾部才能解析 UDF）。所以不需要"开发支持"，它已经在工作。

真正慢的那一环是 **UDF 目录枚举 16 秒**：播放器要先把这个 ISO 里的 UDF 目录树列出来，才能找到主影片。如果服务器不支持 Range，每一次目录读取都会退化成"从头下载"，16 秒就从这里来——**跟缓存开关无关，关缓存也治不了**。

而 `vfs.stream.fast` 是第三方插件，**不在本仓库**（全项目 g/repo 搜过，只在日志和我们的分析文档里出现）。所以我没法改它的代码，能在本仓库做的只有：把 Kodi 那层冗余缓冲关掉，以及——把测量这件事真正做出来。

## 五、新增 `scripts/strm-probe.py`

起播慢这件事反复讨论了几轮，一直缺一个硬数字。这个脚本绕开 Kodi，从盒子出发走一遍同样的网络路径，把时间拆成四段：

1. **跳转链**：逐跳计时，每跳的状态码 + Location
2. **最终响应头**：`Accept-Ranges` / `Content-Range` / `Server`，并从 `Content-Range` 反推源总大小
3. **TTFB**：发出请求到收到响应头
4. **吞吐**：独立发一次 `Range: bytes=0-N` 读样本，算 MB/s，并对照 4K 原盘 80 Mbit/s 的门槛判断够不够

两个设计细节是踩过坑才这么做的：

- **不用 HEAD**：实机日志里 FastVFS 的 HEAD 探测被上游回 403（`Stat Failed. HTTP=403`），HEAD 在很多 CDN/反代上被禁。改用 `GET + Range: bytes=0-0`。
- **两段式请求**：探测只取 1 字节（快），吞吐必须另发一次请求。第一版图省事复用了同一个响应，结果只会读到 1 字节、算出来的"带宽"是假的。

用法：

```sh
python3 strm-probe.py /storage/movies/xxx.strm      # 直接读 .strm 里第一行 URL
python3 strm-probe.py "http://nas:8080/a.iso"       # 或直接给 URL
python3 strm-probe.py URL --range 8388608           # 采样 8MB
```

判读口诀（写在脚本输出里）：

| 现象 | 结论 |
|---|---|
| TTFB 大、吞吐高 | 建连/302/鉴权慢，**跟缓存无关**，关缓存没用 |
| TTFB 小、吞吐低 | 带宽真不够，**这时需要缓存，别关** |
| `Accept-Ranges` 缺失 | ISO 随机读退化成整段下载 —— 这才是 UDF 展开 16 秒的常见原因 |

### 测试（本地起了带 302 和 Range 的真 HTTP 服务，8 MB 镜像文件）

| 场景 | 期望 | 结果 |
|---|---|---|
| 302 → 支持 Range 的 ISO | 逐跳计时 + 206 + 源总大小 8.0 MB + 吞吐 | ✅ |
| 服务器不支持 Range（短读） | 提示"这个吞吐不能当带宽用" | ✅ |
| 404 | exit 1 + "先解决连通性/鉴权" | ✅ |
| 连接被拒（端口关闭） | `hop0 ERR` + exit 1，无 traceback | ✅ |
| 空 .strm | 明确报错 exit 1 | ✅ |
| 参数缺失（`--range` 无值） | exit 2 | ✅ |

## 六、没做的事

| 项目 | 原因 |
|---|---|
| 改 FastVFS 的 UDF 枚举逻辑 | 它是第三方插件，源码不在本仓库；改不了 |
| 让 Kodi 跳过 UDF 枚举直接播主影片 | 需要改 Kodi 核心 C++，本机无法编译整镜像（无 `/dev/loop`、2 核 3.9G） |
| 把 `memorysize` / `readfactor` 一并调整 | 实机这三项都带 `default="true"`，是 CoreELEC 默认值；`buffermode=3` 下它们不生效，动了没意义 |
| 出厂默认开 `vfs.stream.fast` | 它已经装在设备上；仓库里没有它的包定义，我没法凭空造一个 |

## 七、下一步怎么用

拿到真数字只要三步：

1. 有线接一次，`strm-probe.py` 跑同一个 .strm，记下 TTFB 和 MB/s；
2. 换 WiFi 再跑一次，对比；
3. 如果两次 TTFB 差不多、而总起播时间差很多，说明瓶颈在 UDF 枚举（取决于服务器要不要重下），不在链路——那时该动的是服务器端 Range 支持，不是盒子。

这一步做完，"起播慢"就能从感觉变成三个具体数字，也才有依据判断到底要不要为它牺牲缓存。