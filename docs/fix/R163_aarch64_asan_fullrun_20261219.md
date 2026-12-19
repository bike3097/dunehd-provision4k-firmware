# R163 aarch64 ASan 全家桶执行与脚本修复回执

日期：2026-12-19
分支：`coreelec-21-cpm`
基线：`4e58dd2636` → `48cb100113`（fast-forward 合并 GitHub R163 4 提交）

---

## 一、拉取

从 GitHub 拉取并合并 4 个新提交：

| 提交 | 内容 |
|---|---|
| `674094c507` | docs: R163 下一轮执行计划 |
| `e353eae38a` | docs(R163): 要求人工播放测试与日志采集 |
| `46bc629e1e` | docs(R163): 登记 DV L5 字幕 mode=1 bug |
| `48cb100113` | fix(R163): DV L5 字幕信号 mode=1 稳定性修复 |

合并后本地与 GitHub 一致（`48cb100113`）。Gitee 本次未拉取/未推送（用户本轮未要求）。

---

## 二、环境准备

本机原先缺 aarch64 交叉工具链，`asan-aarch64.sh` 走 SKIP。本轮安装：

- `gcc-aarch64-linux-gnu` 13.3.0
- `qemu-aarch64` 8.2.2
- arm64 sysroot `/usr/aarch64-linux-gnu`

安装中遇到境外第三方 apt 源（llvm/nvidia/github-cli/google-chrome）拖慢 update，临时禁用后用腾讯云源完成安装，随后已恢复全部源配置。

---

## 三、问题定位与修复

### 3.1 现象

工具链装齐后首次运行 `asan-aarch64.sh`，8 组参数全部 `rc=139`（段错误），输出 `qemu: uncaught target signal 11 (Segmentation fault)`。

### 3.2 分离变量定位

| 实验 | 结果 | 结论 |
|---|---|---|
| 普通交叉编译（无 sanitizer）+ qemu 跑 | rc=1（合法退出码） | 源码与 qemu 基础运行正常 |
| 最小 ASan hello + qemu 动态 libasan | rc=139 | 与被测源码无关，是环境问题 |
| 动态 libasan 各种 ASAN_OPTIONS / setarch -R | 仍 rc=139 | 非参数可绕过 |
| strace 追踪 | 段错误在 ASan shadow memory 初始化，伴 `failed to intercept '__isoc99_printf'` | qemu-user + 动态 libasan 的 PLT/intercept 冲突 |
| **静态链接 `-static-libasan -static-libubsan`** | **最小 hello 与真实 C 文件 8 组参数全 PASS** | 找到解法 |

根因：qemu-user 8.2.2 下动态 libasan 的 intercept 机制与 qemu 地址空间冲突，在 ASan 初始化阶段段错误，连最小程序也复现。静态链接 sanitizer 运行时可绕过。

### 3.3 脚本修复

修改 `scripts/asan-aarch64.sh`：

- 编译命令加入 `-static-libasan -static-libubsan`；
- 头部注释补充根因与解法说明。

属构建期测试脚本改动，按 R163 文档阶段5判定**不触发固件重编**。

---

## 四、最终结果

| 门禁 | 修复前 | 修复后 | 证据 |
|---|---|---|---|
| `bash scripts/asan-aarch64.sh` | FAIL（8×rc=139） | **PASS（8 组参数），rc=0** | `docs/fix/logs/R163/asan-aarch64.txt` |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1 | **FAIL=0 SKIP=0** | 交叉 ASan SKIP 已消除 |

关闭项：R163 文档 WB-R162-02（aarch64 ASan+UBSan）、DoD 中「aarch64 ASan+UBSan 8 组参数 PASS」与「lint.sh FAIL=0 SKIP=0」。

---

## 五、本轮未做（非本轮要求）

- R163-DV-L5-01（DV L5 字幕 mode=1 运行时 bug）：源码补丁已随 R163 合入，但需全量构建 + 真机 sysfs 验证，本轮未动。
- 其余 ci-local 缺口（libcurl≥7.83、JDK+ant、Kodi 基线 tar）：未处理。
- 全量重编 / 发布：本轮未要求，未执行。
- Gitee 推送：本轮未要求，未执行（本地与 Gitee 均停在 `48cb100113` / `6230c1a71d` 离散状态，见下）。

> 远端口径：本地与 GitHub 均为 `48cb100113`；Gitee 停在 `6230c1a71d`（落后 R160/R161/R162/R163 及本回执），需令牌授权推送。
