# R277：beta119 蓝光 ISO 播放后 Kodi 退出卡死（`Exiting the application...` 后超时 SIGKILL，黑屏约 17 秒）

## 一、真机现场与结论

- 设备：Dune HD Pro Vision 4K，`1.0.1R1beta119`（内核 4.9.269，Kodi 21.3），SSH `192.168.1.12`。
- 前置：beta119 已包含 R276（dune-control 延迟重启 + systemd-run 独立定时器 + `kodi.service TimeoutStopSec=15`）。
- 现象：通过 DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕切换开/关，插件脚本已干净退出、无 `script didn't stop in 5 seconds - let's kill it`，但 Kodi 仍卡在 `Exiting the application...`，systemd 等满 15 秒 `State 'stop-sigterm' timed out. Killing.` 后 SIGKILL，黑屏约 17 秒。
- 结论：R276 只解决了「脚本被强杀 / 30 秒兜底」这一层；真正根因是 Kodi 源码 `DVDInputStreamBluray.cpp` 的 `BdCloseWorker` 单例。只要本次 Kodi 进程播放过蓝光（ISO/BD），该单例就会构造一个 **detached 且永不退出** 的 worker 线程阻塞在 `m_cv.wait()`。Kodi 进程退出时 C++ 静态析构销毁该单例，主线程在 `pthread_cond_destroy(m_cv)` 中等待仍在 `m_cv` 上睡眠的 worker，形成永久挂死。未播放蓝光的会话不会构造该单例，因此表现为“有时正常、有时卡死”。

## 二、beta119 真机动态取证

### 1. 对照测试（同一台 beta119，同一套 R276 代码）

| 时间 | 触发前状态 | systemd 停 Kodi | Kodi 退出 | 结果 |
|---|---|---|---|---|
| 22:15:33–22:15:52 | 正在播放《双子杀手》UHD ISO（15044），虚拟环绕 on→off | 22:15:35 | 22:15:42.407 `Exiting the application...` 后无输出 | 15s 超时 SIGKILL（22:15:50），黑屏约 17s |
| 22:16:48–22:16:57 | 新 Kodi 未播放过蓝光（空闲），vsurround off→on | 22:16:48.638 | 正常退出 | `Deactivated successfully` 22:16:55.093（全程 6.45s），无超时 |
| 22:18:00–22:18:08 | 正在播放 1080p MKV《暴雪将至》（14605），vsurround on→off | 22:18:00.783 | 正常退出 | `Deactivated successfully` 22:18:05.794（全程 5.01s），无超时 |
| 22:19:17–22:19:34 | 正在播放《双子杀手》UHD ISO（15044），当前进程 vsurround 为 off（无 override） | 22:19:17.036 | 22:19:22.764 `Exiting the application...` 后无输出 | 15s 超时 SIGKILL（22:19:32.284），新 Kodi 22:19:33.667 启动 |
| 22:20:57–22:21:16 | 再次播放《双子杀手》UHD ISO（15044），当前进程 vsurround 为 on | 22:20:57.832 | 22:21:09.979 `Exiting the application...` 后无输出 | 15s 超时 SIGKILL（22:21:13.034），新 Kodi 22:21:16.023 启动 |

对照结论：

- 挂死与 dune-control 脚本无关：插件日志完整记录 `args=['off']`/`args=['on']`、`args=['restart'] out=vsurround: Kodi restart scheduled (about 2s, detached)`、`Kodi 重启调度 -> 成功`，且 `kodi.old.log` 无 `script didn't stop in 5 seconds`。
- 挂死与虚拟环绕 SO / override 无关：22:19 那轮触发时当前 Kodi 进程加载的是 stock ALSA（override absent、vsurround off），同样挂死。
- 挂死与“正在播放中重启”本身无关：22:18 在播放 MKV 中重启干净退出；空闲重启也干净退出。
- 两次挂死都发生在本次 Kodi 进程播放过《双子杀手》UHD 蓝光 ISO 之后；未播放蓝光的两轮均干净退出。

### 2. gdb 线程栈（22:21:10，挂起窗口内现场抓取）

观察脚本检测到 `kodi.old.log` 出现 `Exiting the application...` 后立即 `gdb -p 11315 -batch -ex 'thread apply all bt'`，得到 11 个残留线程，关键两处：

```text
Thread 1 (Thread 0xf15cb040 (LWP 11315) "kodi.bin"):
#0  0xf2c4fc84 in pthread_cond_destroy () from /usr/lib/libc.so.6
#1  0xf2e3e5f8 in std::condition_variable::~condition_variable() () from /usr/lib/libstdc++.so.6
#2  0xf2e3e5f8 in std::condition_variable::~condition_variable() () from /usr/lib/libstdc++.so.6
#3  0x007e4398 in ?? ()

Thread 11 (Thread 0xcecfa180 (LWP 11831) "VideoPlayer"):
#0  0xf2c4dc20 in ?? () from /usr/lib/libc.so.6
#1  0xf2c4dd60 in ?? () from /usr/lib/libc.so.6
#2  0xf2c50984 in pthread_cond_wait () from /usr/lib/libc.so.6
#3  0x007e3fe8 in ?? ()
```

对应反汇编（`kodi.bin` 0x7e43xx 段）：

```arm
0x7e4388: add r0, r5, #72      ; m_idleCv
0x7e438c: bl  std::condition_variable::~condition_variable()
0x7e4390: add r0, r5, #24      ; m_cv
0x7e4394: bl  std::condition_variable::~condition_variable()
0x7e4398: mov r0, r5           ; 返回地址 → 主线程卡在 m_cv 的析构
```

`0x7e3fe8` 处则是同一对象 `m_cv`（`r4+24`）上的 `condition_variable::wait` 返回点（前面比较 `[r4+0x80]`/`[r4+0x90]` 队列头尾）。线程名 `VideoPlayer` 是因为 `BdCloseWorker` 线程由播放线程创建、继承线程名。

对象布局与源码 `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamBluray.cpp` 的 `BdCloseWorker` 完全吻合：

- 成员顺序 `m_mutex`、`m_cv`(偏移 24)、`m_idleCv`(偏移 72)、`m_queue`、`m_busy`、`m_thread`。
- 构造函数：`m_thread(&BdCloseWorker::Run, this) { m_thread.detach(); }`，`Run()` 是 `for (;;)` 死循环，任务队列为空时永久阻塞在 `m_cv.wait(lock, [this]{ return !m_queue.empty(); })`。
- `Instance()` 原实现为函数局部静态对象 `static BdCloseWorker instance;`；`CDVDInputStreamBluray::Open()` 入口调用 `BdCloseWorker::Instance().WaitForIdle()`，因此**只要本次 Kodi 进程打开过蓝光（ISO/BD），该单例必然构造**；`Close()` 把 `bd_close` 投递到队列后由 detached 线程异步关闭。
- Kodi 退出时，`__cxa_atexit` 触发 `~BdCloseWorker()`：没有自定义析构去通知 worker 退出并 join，编译器内联析构成员时依次销毁 `m_idleCv`、`m_cv`；此时 worker 仍阻塞在 `m_cv.wait()` 上，glibc 的 `pthread_cond_destroy()` 无法完成，主线程永远停在这里，systemd 只能等到 `TimeoutStopSec=15` 后 SIGKILL。
- 另有一个残留线程 TID 11830 也阻塞在 `pthread_cond_wait`（`0x015ccaf0`）。经 R278 日志复查：该地址位于 `CFastCurlFile`/FastVFS `DeferredSessions` 的清理线程 `CleanupLoop()`（`m_cv.wait(lock)`），并非第二个静态析构死锁；`~DeferredSessions()` 会先置 `m_running=false`、`notify_all()` 再 `join()`，R277 让主线程越过 `~BdCloseWorker` 后可正常唤醒并 join 该线程。真机验证 beta120 时仍应确认退出耗时正常。

这解释了 beta118 与 beta119 两轮的现象差异：beta118 是 30s 超时且还叠加强杀插件脚本，约 34s；beta119 修掉了脚本层并把超时降为 15s，所以约 17s，但 `BdCloseWorker` 的静态析构死锁一直在，只要之前播过蓝光就会卡。

## 三、修复（R277）

新增 Kodi 补丁：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-135-r277-bdclose-worker-exit-hang.patch`

- 将 `BdCloseWorker::Instance()` 的进程级单例改为堆分配且有意不在进程内释放：

  ```cpp
  static BdCloseWorker* instance = new BdCloseWorker();
  return *instance;
  ```

- 原因：该单例内部是 detached 的常驻 worker，设计上生命周期就是整个 Kodi 进程。改为进程级堆对象后，Kodi 退出时不再运行 `~BdCloseWorker()`，不会对仍有等待者的 `m_cv` 执行 `pthread_cond_destroy`；主函数返回后进程退出，内核回收该堆内存并终止残留 worker。
- 不改变 `Open()` 的 `WaitForIdle()`、`Submit()` 异步 `bd_close` 顺序、libbluray 播放流程；不修改 dune-control / vsurround-ctl / kodi.service（R276 保留）。
- 备注：`TimeoutStopSec=15` 继续保留作为其他插件拖慢退出时的兜底，但本修复不依赖超时强杀。

## 四、测试与门禁

- 在原始 `/tmp` 上游 `DVDInputStreamBluray.cpp` 上 `patch -p1 --fuzz=0 --dry-run` 通过，实际应用后第 187 行为 `static BdCloseWorker* instance = new BdCloseWorker();`；此前按序叠加同文件前序补丁 R211/R221/R222 后应用本补丁仅偏移 `-2` 行，无 `.rej/.orig`。
- `scripts/smoke-test-dune`：补丁计数 33→34 的既有断言全部同步；新增 R277 门禁校验补丁内容/顺序（134→135→dovi）、`compile_check_all.sh` 中 `P_R277`/`--patch "$P_R277"`/零 fuzz 应用/34 补丁计数、两份文档存在。实跑结果：`PASS=381 FAIL=0 SKIP=113`（无镜像产物时 113 条镜像级判据按设计 SKIP），退出码 0。
- `bash scripts/lint.sh`：`LINT_EXIT=0`，Python/Shell/C/Skin 均无错误；`python3 tools/kodi-r243/test_volume_curve.py` 与 `python3 tools/dune-control-r272/test_vsurround_menu.py` 均通过。
- `tools/emby-r146/compile_check_all.sh`：纳入第 34 个补丁（`P_R277`，位于 `P_R266` 之后），WB 构建树有权威基线 tar 与 compile_commands 时将编译检查 `DVDInputStreamBluray.cpp`；当前云主机无构建产物按设计 SKIP。
- 真机验证待下一版 WB 重编 `kodi.bin`（R277 修改 C++，必须重编 Kodi；当前 beta119 设备上的二进制仍是未修复版本）。

## 五、beta120 真机验收清单

1. 播放蓝光 ISO（如《双子杀手》15044 或任一 BD ISO）≥10 秒后，在保持/停止播放两种情况下触发一次 Kodi 重启（虚拟环绕开/关切换或 `systemctl restart kodi.service` 均可）。
2. `journalctl -u kodi.service` 必须看到 `Stopping kodi.service...` → `Deactivated successfully` → `Started kodi.service`，全程约 4–8 秒；不得出现 `State 'stop-sigterm' timed out. Killing.`、`Killing process ... SIGKILL`、`Failed with result 'timeout'`。
3. `kodi.old.log` 中 `Exiting the application...` 之后进程应迅速退出，不再滞留到 15 秒；`dune-control` 不应出现 `script didn't stop in 5 seconds`。
4. 连续重复第 1 步 3 次（含 UHD ISO、普通 MKV、空闲三种状态），每次均干净退出；重启后回桌面正常、无 `kodi_crash.log`。
5. 重启后确认虚拟环绕状态与操作一致，播放蓝光/TrueHD 音频链路正常，`dune-selftest.sh` FAIL=0。
