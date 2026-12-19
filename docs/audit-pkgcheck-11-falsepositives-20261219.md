# WB-R162-09 · pkgcheck 11 条 FAIL 逐条误报复核

日期：2026-12-19
工具：`tools/pkgcheck`（报告型工具，恒返回 0，不阻断任何门禁）
结论：**11 条全部确认为脚本误报**，无一条是真实缺陷；未放宽任何判定规则。

---

## 一、复核方法

1. 运行 `bash tools/pkgcheck`，提取全部 FAIL 行（去除 ANSI 颜色码后解析）。
2. 对每条 FAIL 打开对应 `package.mk` 源码，核对触发点上下文。
3. 逐条给出误报依据与对应行号。

工具的两条判定规则：

| 规则 | 实现 | 缺陷 |
|---|---|---|
| `late binding violation` | 检测在变量赋值行之后又引用该变量的写法 | 不区分"引用前文已赋值变量"（合法）与真正的晚期绑定 |
| `duplicate function def` | `grep -E ".*() {"` 抓取形如 `xxx() {` 的行后按函数名去重 | 正则不要求行首为函数名，会把普通 shell 命令行一并匹配 |

---

## 二、逐条复核记录

### 第 1 条 · `packages/addons/service/syncthing/package.mk` · duplicate function def · `find $`

**触发点**：第 35–36 行

```make
post_make_target() {
  # fix wrong permissions which prevents folder to be removed without sudo
  find ${PKG_BUILD} -type f -perm 0444 -exec chmod 0644 {} +
  find ${PKG_BUILD} -type d -perm 0555 -exec chmod 0755 {} +
}
```

**误报依据**：规则用 `grep -E ".*() {"` 匹配函数定义。第 35 行的
`find ${PKG_BUILD} -type f -perm 0444 -exec chmod 0644 {} +` 末尾含 `{} +`，
正则 `.*() {` 匹配其中的 `{} `，于是被当作"名为 `find $` 的函数定义"。
第 36 行同理。

实际该文件只有一个函数 `post_make_target()`，无重复定义。

**结论**：误报（多行 `find ... {}` 命令行被误匹配为函数定义）。

---

### 第 2 条 · `packages/addons/tools/jre.zulu/package.mk` · late binding violation · ref PKG_SHORTDESC

**触发点**：第 11–12 行

```make
PKG_SHORTDESC="Java Runtime Environment 8 for Blu-ray Disc Java menus from Azul Systems."
PKG_LONGDESC="${PKG_SHORTDESC}"
```

**误报依据**：`PKG_SHORTDESC` 在**紧邻的上一行已经赋值**，`PKG_LONGDESC` 引用的是
前文已定义的变量，属于 CoreELEC package.mk 的标准写法（短描述作为长描述）。
不是晚期绑定。

**结论**：误报（引用前文已赋值变量）。

---

### 第 3 条 · `packages/sysutils/kodi-data-ram/package.mk` · late binding violation · ref PKG_SHORTDESC

**触发点**：第 9–10 行

```make
PKG_SHORTDESC="Pin Kodi's hot data in a RAM tmpfs to bypass a slow SD card"
PKG_LONGDESC="${PKG_SHORTDESC}"
```

**误报依据**：同第 2 条，`PKG_SHORTDESC` 在上一行已赋值。

**结论**：误报。

---

### 第 4 条 · `packages/sysutils/kodi-tmpfs-log/package.mk` · late binding violation · ref PKG_SHORTDESC

**触发点**：第 9–10 行

```make
PKG_SHORTDESC="Kodi temp/log on a RAM tmpfs to avoid SD-write playback stutter"
PKG_LONGDESC="${PKG_SHORTDESC}"
```

**误报依据**：同第 2 条，`PKG_SHORTDESC` 在上一行已赋值。

**结论**：误报。

---

### 第 5 条 · `projects/Amlogic-ce/devices/Amlogic-ne/packages/sysutils/inject_bl301/package.mk` · late binding violation · ref PKG_SOURCE_NAME

**触发点**：第 6、9 行

```make
PKG_SOURCE_NAME="${PKG_NAME}-${ARCH}-${PKG_VERSION}.tar.xz"
PKG_URL="https://sources.coreelec.org/${PKG_SOURCE_NAME}"
```

**误报依据**：`PKG_SOURCE_NAME` 在第 6 行已赋值，`PKG_URL` 引用前文已定义变量，
是标准写法。

**结论**：误报。

---

### 第 6 条 · `projects/Amlogic-ce/packages/multimedia/libamcodec/package.mk` · late binding violation · ref PKG_SOURCE_NAME

**触发点**：第 23–24 行

```make
PKG_SOURCE_NAME="${PKG_NAME}-${ARCH}-${PKG_VERSION}.tar.xz"
PKG_URL="https://sources.coreelec.org/${PKG_SOURCE_NAME}"
```

**误报依据**：同第 5 条，`PKG_SOURCE_NAME` 在上一行已赋值。

**结论**：误报。

---

### 第 7 条 · `projects/Amlogic-ce/packages/multimedia/libdovi/package.mk` · late binding violation · ref PKG_SOURCE_NAME

**触发点**：第 23–24 行

```make
  PKG_SOURCE_NAME="${PKG_NAME}-${ARCH}-${PKG_VERSION}.tar.xz"
  PKG_URL="https://sources.coreelec.org/${PKG_SOURCE_NAME}"
fi
```

**误报依据**：同第 5 条。这两行位于 `if` 块内（缩进 2），`PKG_SOURCE_NAME`
在其上一行已赋值。

**结论**：误报。

---

### 第 8 条 · `projects/Amlogic-ce/packages/multimedia/libdovi/package.mk` · duplicate function def · `makeinstall_target()`

**触发点**：第 45、54 行

```make
if [ "${BUILD_FROM_SRC}" = "yes" ]; then
...
makeinstall_target() {
  cargo cinstall ${CARGO_BUILD_OPTS} --destdir ${SYSROOT_PREFIX}
  cargo cinstall ${CARGO_BUILD_OPTS} --destdir ${INSTALL}
}
else
...
makeinstall_target() {
  : #
}
fi
```

**误报依据**：两个同名函数分别位于 `if` / `else` 的**互斥分支**内，运行时只会
执行其中一个，shell 层面不存在重复定义。这是 `BUILD_FROM_SRC` 条件编译的
标准写法。

**结论**：误报（条件分支内同名函数）。

---

### 第 9 条 · `projects/Amlogic-ce/packages/multimedia/libdovi/package.mk` · duplicate function def · `make_target()`

**触发点**：第 40、50 行

```make
if [ "${BUILD_FROM_SRC}" = "yes" ]; then
...
make_target() {
  cargo fetch ${CARGO_BASE_OPTS}
  cargo cbuild ${CARGO_BUILD_OPTS}
}
else
make_target() {
  cp -PR * ${SYSROOT_PREFIX}
}
fi
```

**误报依据**：同第 8 条，`if` / `else` 互斥分支内的同名函数。

**结论**：误报（条件分支内同名函数）。

---

### 第 10 条 · `projects/Amlogic-ce/packages/sysutils/inject_bl301/package.mk` · late binding violation · ref PKG_SOURCE_NAME

**触发点**：第 7、10 行

```make
PKG_SOURCE_NAME="$PKG_NAME-$ARCH-$PKG_VERSION.tar.xz"
PKG_URL="https://sources.coreelec.org/$PKG_SOURCE_NAME"
```

**误报依据**：同第 5 条，`PKG_SOURCE_NAME` 在上一行已赋值（此处用无花括号形式，
语义等价）。

**结论**：误报。

---

### 第 11 条 · `projects/Amlogic-ce/packages/tools/ceemmc/package.mk` · late binding violation · ref PKG_SOURCE_NAME

**触发点**：第 21–22 行

```make
PKG_SOURCE_NAME="${PKG_NAME}-${ARCH}-${PKG_VERSION}.tar.xz"
PKG_URL="https://sources.coreelec.org/${PKG_SOURCE_NAME}"
```

**误报依据**：同第 5 条，`PKG_SOURCE_NAME` 在上一行已赋值。

**结论**：误报。

---

## 三、汇总

| 规则 | 条数 | 误报类型 |
|---|---|---|
| `duplicate function def` | 3 | 1 条多行 `find ... {}` 命令行被误匹配；2 条 `if`/`else` 互斥分支内同名函数 |
| `late binding violation` | 8 | 全部为"引用前文已赋值变量"（`PKG_SHORTDESC` 3 条、`PKG_SOURCE_NAME` 5 条） |
| **合计** | **11** | **全部误报，0 条真实缺陷** |

**未放宽任何判定规则**，也未修改 `tools/pkgcheck` 解析器 —— 按 R162 文档要求
"如需治理解析器，单独开提交/分支，不与本轮修复混提"。

补充说明：`tools/pkgcheck` 为**报告型工具**，恒返回 0，且**未接入**
`ci-local.sh` / `lint.sh` / `smoke-test-dune` 任一门禁，因此这 11 条 FAIL
不阻断构建与发布流程。

---

## 四、遗留（需单独分支处理，本轮不做）

1. `duplicate function def` 规则的正则应改为要求函数名位于行首
   （如 `^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*\(\)[[:space:]]*\{`）。
2. `late binding violation` 规则应区分"引用前文已赋值变量"与真正的晚期绑定，
   可通过维护已赋值变量集合实现。

两项均属工具治理，建议独立提交。
