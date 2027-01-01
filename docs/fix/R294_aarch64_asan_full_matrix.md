# R294：aarch64 ASan+UBSan 全家桶全量纳入（全部可运行/可编译 C 代码）

- 日期：2027-01-01
- 基线：`coreelec-21-cpm` `464947fb63`（`1.0.1R1beta127`）
- 范围：`scripts/asan-aarch64.sh` 扩展为覆盖仓库全部 11 个 C 源文件的 aarch64 交叉编译 ASan+UBSan 全家桶；不改固件产物、不升版。

## 一、覆盖矩阵

| 组 | 覆盖源码 | 运行方式 | 判据 |
|---|---|---|---|
| A | `scripts/lint-scope.txt` `c:` 段 `wait-time-sync.c` | 静态 ASan+UBSan 交叉编译 + `qemu-aarch64`，8 组参数矩阵 | 无 sanitizer 报错、不超时、合法/非法退出码符合预期 |
| B | `c-plugin:` 段 `alsa-plugins-vsurround` 6 个 C 文件（`pcm_vsurround.c`、`vsurround_core.c` 与 4 个 host 测试） | core / plugin load / plugin effect / config override 全部静态 ASan+UBSan 交叉编译 + `qemu-aarch64`；插件 `.so` 交叉编译供 qemu 内 `libasound` 动态加载 | core 全 PASS；load enable=0/1 五种格式/声道全 PASS；effect s16/s32/float bypass 逐位一致且 enabled 输出有差异；override 配置校验通过 |
| C | `packages/linux-firmware/intel-ucode/sources/intel-microcode2ucode.c` | 静态 ASan+UBSan 交叉编译 + `qemu-aarch64`，非法行/合法行两组输入 | 无 sanitizer 报错、退出码 0 |
| D | `projects/Amlogic-ce/packages/multimedia/obu_util/sources/*.c`（第三方库，3 文件，无 main） | aarch64 `-fsanitize=address,undefined -c` 逐文件编译检查 | 3 文件编译 0 错误 |

## 二、arm64 ALSA sysroot 准备

qemu-user 下动态加载 `libasound.so.2` 需要 arm64 ALSA 头/库与 `/usr/share/alsa` 配置。脚本通过 `prepare_alsa_sysroot()` 在 WB 构建机缓存目录自动准备（默认 `AARCH64_ALSA_SYSROOT`，可从腾讯云 ubuntu-ports 下载 `libasound2-dev_1.2.11-1ubuntu0.6_arm64.deb` 与 `libasound2t64_1.2.11-1ubuntu0.6_arm64.deb` 解包，并建立 `lib -> /usr/aarch64-linux-gnu/lib` 软链与 `/usr/share/alsa` 副本）；不改动系统包管理、不进入 git 仓库。若离线且 sysroot 未就绪，仅 B 组记 SKIP 并明确提示，A/C/D 组照常执行。

## 三、qemu-user 边界说明

- `detect_leaks=0`：qemu 用户态下 LeakSanitizer 依赖 ptrace，无法工作；内存越界与 UBSan 仍启用。
- `-static-libasan -static-libubsan`：qemu-user 下动态 libasan 的 PLT/intercept 与 qemu 地址空间冲突，会在初始化阶段段错误；所有可执行测试静态链接 sanitizer 运行时。
- 被 ALSA 动态加载的插件 `.so` 不带 sanitizer 运行时（加载器已静态链接，动态 libasan 会报 `ASan runtime does not come first`）；插件源码另受 `cppcheck`/`clang-tidy` 静态检查及 host 侧带 ASan+UBSan 的 `run_host_tests.sh` 覆盖。

## 四、验证结果

- `bash -n` / `dash -n` / `shellcheck -s bash -S warning`：全部通过。
- `bash scripts/asan-aarch64.sh`：`== aarch64 ASan+UBSan 全家桶: PASS=4 FAIL=0 SKIP=0 (共 4 组) ==`（约 12 秒）。
- `scripts/lint.sh`、`scripts/ci-local.sh`、`scripts/audit-extra-scope.sh` 均复用该脚本，构建前后两轮全量门禁 `GATES FAILS=0`。
