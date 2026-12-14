# R72 中文界面默认化 + 国内默认参数

对应版本：R72　日期：2026-12-14　范围：Kodi 默认配置（Amlogic-ng）+ 存量迁移脚本

## 一、诉求

> 把 kodi 默认（该关的）关闭或禁用，语言默认设置简体中文，参考 kodi 修改简体中文语言方法进行修改，内置参数设置默认修改国内用户使用体验。

## 二、先说一个关键事实：中文不是"改一个语言项"就完事

Kodi 的界面文字 = 语言 addon 提供的翻译，界面字形 = 皮肤字体集提供的 ttf/otf。**这是两套东西**，只切语言不换字体，结果是一屏方块。Kodi 官方 FAQ 的原话是：

> The reason is that the default font pre-installed with Kodi does not support Chinese Unicode Font display.

正确顺序是**先字体、后语言**，国内教程（奇珀、什么值得买等）也都特别标注"非常重要！！！否则会乱码"。

### 本固件的皮肤刚好自带简中字库

`packages/mediacenter/kodi-theme-modv2/files/xml/Font.xml` 里一共 4 个字体集：

| 字体集 id | 用的字体文件 | 有 CJK 吗 |
|---|---|---|
| `Default` | NotoSans-Regular.ttf / NotoSans-Bold.ttf | ❌ 没有 |
| `Arial` | arial.ttf | ❌ 没有 |
| **`Arial Unicode MS`** | **NotoSansCJKsc-Regular.otf** | ✅ 简中全字库 |
| `Economica` | Economica-*.ttf | ❌ 没有 |

也就是说**中文字库已经在包里了**（`NotoSansCJKsc-Regular.otf`），不需要额外下载字体、不需要往镜像里塞几十 MB 的 ttf，只要把 `lookandfeel.font` 指向 `Arial Unicode MS` 即可。这是这次改动最省事的地方。

## 三、实机证据：这条路用户已经自己走过一遍

从 `dune-logs-20261213_212344/guisettings.xml` 取到的原始值：

```xml
<setting id="lookandfeel.font">Arial Unicode MS</setting>          <!-- 无 default 属性 -->
<setting id="locale.language">resource.language.zh_cn</setting>    <!-- 无 default 属性 -->
```

判读：Kodi 落盘时会给"从未改过"的项加 `default="true"` 属性。这两行**都没有**该属性，说明是用户手动在设置里点出来的——正好印证"要中文就得这么设"。同一份文件里 `lookandfeel.enablerssfeeds` 带着 `default="true"`，可见属性机制确实在用。

所以本轮的活儿是：把用户手工做过的事变成出厂默认。

## 四、改了什么

### 4.1 出厂默认（`devices/Amlogic-ng/kodi/guisettings.xml`）

| 设置项 | 值 | 说明 |
|---|---|---|
| `locale.language` | `resource.language.zh_cn` | 界面简体中文。值必须是语言 addon 的 **id**，不是 `Chinese (Simple)` 这种显示名 |
| `lookandfeel.font` | `Arial Unicode MS` | 简中字库字体集，缺它必然方块 |
| `lookandfeel.enablerssfeeds` | `false` | 关掉首页 RSS 新闻跑马灯（Kodi 21 默认已是 false，这里写死防止上游改默认） |
| `addons.unknownsources` | `true` | 允许从 zip 装第三方插件——见下方取舍 |

R64 的三项（24 小时制、关按键音、蓝光 C 区）保持不变。

**关于 `addons.unknownsources` 的取舍**：Kodi 默认 false，官方把它标成红色安全警告。但国内用户 99% 的第一个动作就是装第三方插件库，不开这项等于什么都装不了——这正是"反操作"的核心一条。它只放开"用户主动装本地 zip"，不开放任何网络入口，与 R58 关掉 8080 免密 Web 服务是两件事。文件里已注明"想保持最严口径就删这行"。

### 4.2 存量机器迁移（`cn-defaults-heal.py` 新增 R72 阶段）

出厂默认只对全新 `/storage` 生效，老用户配置里写死的值不会回头读系统默认。所以加一段迁移，但**判据很克制**：

> 只改带 `default="true"` 的项，也就是"用户从来没动过"的项。

用户手选过英文、或换过别的字体，该项的 `default` 属性就没了，脚本一律不碰。这比 R64 的"无条件收敛一次"更保守，因为语言/字体是最强的个人偏好，强改会让人以为系统出毛病。

两个阶段各用独立标记：

- `/storage/.config/.cn-defaults-r64-applied`（既有，24h/按键音/C 区）
- `/storage/.config/.cn-defaults-r72-language-applied`（新增，语言/字体）

不能共用标记：共用会导致已升过 R64 的机器永远不跑语言迁移；而如果让 R72 覆盖 R64 的标记，又会在重跑时把用户后来改回的 12 小时制翻回 24 小时制。

## 五、测试

### 5.1 配置合并链（跑的是 Kodi 打包时真正用的 `xml_merge.py`）

```
packages/mediacenter/kodi/config/guisettings.xml      (5 行，近乎空)
projects/Amlogic-ce/packages/mediacenter/kodi/config/guisettings.xml   (13 行)
projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml           (本轮改动)
→ /usr/share/kodi/config/guisettings.xml
```

结果：`merge exit=0`，合并后 23 项，**重复 id 为 0**，四项新值全部保留。

之所以专门查重复 id：`xml_merge.py` 的合并键是 `(tag, attrib)`，如果同 id 不同 value 出现在两层，会**两条都留下**，Kodi 读到重复 setting 行为未定义。确认无冲突。

### 5.2 迁移脚本四组功能测试（用真实设备配置当输入）

| 用例 | 输入 | 期望 | 结果 |
|---|---|---|---|
| A 用户已手选中文 | 真实 guisettings | 保持不动 | ✅ |
| A2 用户主动选英文（无 default） | 真实配置改成 en_gb | **保持英文，不得强改** | ✅ |
| B 从未动过（带 `default="true"`，值 en_gb/Default） | 注入属性 | 迁移为中文 + Arial Unicode MS，并摘掉 default 属性 | ✅ |
| C 两项完全缺失 | 极简 guisettings | 补齐到正确分组，XML 仍可解析 | ✅ |
| D 幂等 | 连跑两次 | 第二次零变化 | ✅ |
| E R64 回归 | 老值 1/1 | 仍收敛为 0/3 | ✅ |

A2 是这组测试里最要紧的一条：它证明"尊重用户选择"不是靠注释承诺，而是靠 `default` 属性这个客观判据成立。

### 5.3 静态检查

`scripts/lint.sh`：Python 五项（py_compile / pyflakes / flake8 / pylint / black）全绿，Shell 双壳语法 + shellcheck 0 warning。重构后把没用的 `partial` 导入和废弃的 `_repl` 一并删掉，无死代码。

### 5.4 关于"编译测试"

**完整的 CoreELEC 镜像在这台机器上编不出来**（无 `/dev/loop`、2 核 3.9 GB 无 swap、盘 9.7 GB），这一点前几轮已确认。所以本轮做的是等价验证：

- XML 走的是打包时真正的 `xml_merge.py`，不是自己写的校验器；
- 迁移脚本用**真实设备配置**做输入跑功能测试，不是造数据自娱自乐；
- 静态检查覆盖全部改动的 .py/.sh。

代码路径（`package.mk` 的 `xml_merge` 调用、`skin-selfheal.sh` 的调用点）都核对过，不需要改。

## 六、没做的事（及原因）

| 项目 | 为什么不动 |
|---|---|
| `locale.country` | 实机是 `"Beijing (12h)"`。看着别扭，但 12 小时制已由 `locale.use24hourclock=true` 压住（R64）。改 country 串是字符串枚举项，写错会触发 Kodi `unable to read value of setting` 的日志刷屏——R53 的 `services.webskin` 就栽在这上面 |
| `locale.subtitlelanguage` | 实机值是 `default`。这个下拉的值是语言英文名（`Chinese` / `Chinese (Simplified)` 之类），我无法在本机确认枚举字符串，写错无效果还留日志噪声。**建议你在 Kodi 里手动设一次，告诉我界面显示的确切值，我再固化** |
| `videoscreen.resolution` / `screenmode` | 实机是 26 号模式 / `0192001080060.00000pstd`，这取决于你那台电视和功放的 EDID，写进出厂默认换台电视就黑屏 |
| 皮肤 | 已是 `skin.estuary.modv2`，且 `skin-selfheal.sh` 每次开机强制收敛，不需要动 |
| 第三方源码 | `packages/*/sources` 是上游，不动 |

## 七、真机上怎么确认

刷入后：

1. 首次开机应直接是中文界面，**没有方块**；
2. `设置 → 界面 → 皮肤 → 字体` 应显示 `Arial Unicode MS`；
3. 若出现方块：说明字体没生效，检查 `/storage/.kodi/userdata/guisettings.xml` 里 `lookandfeel.font` 的值，以及 modv2 皮肤目录下有没有 `fonts/NotoSansCJKsc-Regular.otf`；
4. 老机器升级后若仍是英文：看 `/storage/.config/.cn-defaults-r72-language-applied` 有没有生成；如果生成了但没变，说明当年该项被手改过（有 default 属性判据保护），需要手动切一次。