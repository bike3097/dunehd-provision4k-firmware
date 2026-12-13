# 发布 SOP（每次出镜像照做）

按顺序执行，任一步不合规就停，不要"先打完再说"。这是长期守则，每次发版都照做。

## ① 同步并确认基线

```bash
cd ~/blu-ray-player-system-backup
git fetch origin && git status -sb        # 必须干净，且与 origin 一致
git log --oneline -1
```

## ② 版本串三处一致

```bash
v=$(grep -oP 'DUNE_RELEASE_TAG="\K[^"]+' CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/options)
echo "固件版本: $v"
grep -n "beta" CoreELEC-cpm/packages/addons/script/dune-features/scripts/dune-selftest.sh | head -3
head -5 CHANGELOG.md
```

输出里 `betaNN` 只能有一个值。**已知偏差（R60 记录）**：自检脚本头部 `2.8 (R58/beta16…)` 里的 beta16 是 R58 时的前瞻标注，与该版本已发布包（SHA `9cd4d684`）一致，故本版本不动；下一个发版窗口统一改为"脚本版本 + R 号、固件版本运行时读 /etc/os-release"，届时三处一起改、一起重发。

## ③ 体积闸门

```bash
git ls-files -z | xargs -0 ls -l | awk '$5>5242880{printf "%.1fMB %s\n",$5/1048576,$9}'
```

超出 [BINARIES.md](../../BINARIES.md) 登记的五个，说明有东西混进来了。

## ④ 禁用类型闸门

```bash
git ls-files | grep -E '\.(apk|iso|mkv|m2ts|img|bin|7z|rar)$' && echo "违规入库，停"
```

## ⑤ 字体引用一致性（R60 换字体后必查）

```bash
cd CoreELEC-cpm/packages/mediacenter/kodi-theme-modv2
grep -o '<filename>[^<]*</filename>' files/xml/Font.xml | sed 's/<[^>]*>//g' | sort -u \
 | while IFS= read -r f; do [ -f "files/fonts/$f" ] || echo "缺字体: $f"; done
```

只允许输出 `缺字体: arial.ttf`（由 Kodi 本体提供），出现别的就是断链。

> **R64 教训（必读）**：文件存在 ≠ 能被加载。Kodi 字体加载器按扩展名过滤（beta16 起支持 `.ttf|.otf`，
> 见 patch `kodi-100.45-fontmanager-accept-otf`），R60 的 `.otf` 曾被静默跳过、中文全空白且零日志。
> **每次改字体后必须真机冒烟：进桌面后核对中文文字渲染正常**，并确认 kodi.log 字体加载行无
> `skipped, unsupported file extension` 警告。

## ⑥ 皮肤贴图重生成（改过贴图才需要）

确认 `Textures.xbt` 的时间戳晚于 `media/` 下任一文件，否则重生成，避免镜像里是旧图。

## ⑦ 编译与回读

双包编译 + 镜像回读校验，按 `CoreELEC-cpm/scripts/build-dune-dual` 流程，产物核对项沿用 R21 口径（vermagic/alias 匹配）。

## ⑧ 真机自检，重点四项

- 自检首行版本与 ② 一致，脚本版本 v2.8
- WiFi 三项 PASS（wlan0 存在、dhdpcie 探针成功、自愈未触发）
- boot-trace M2 ≤ 20s（R-01 判据）
- kodi-waitonnetwork 不再是 status=110（R-08）

## ⑨ 提交

```bash
git add -A && git commit -m "backup: 同步R<NN>源码快照+<一句话>"
git push origin master
```

提交信息格式固定：`backup: 同步R<NN>源码快照+<改动摘要>`，摘要写清"改了什么/为什么/真机验证结论"，不写"优化若干问题"。

## ⑩ 更新索引与日志

更新 [docs/INDEX.md](../INDEX.md) 与 [CHANGELOG.md](../../CHANGELOG.md)，标清本版覆盖了哪几条 R-xx。

## 强推纪律（仅剔除不合法/超大对象时）

- 强推前必须 `git clone --mirror` 备份到另一块盘或第二个远端
- 强推后所有本地 clone 必须 `git fetch && git reset --hard origin/master`，不许 `git pull`
- 一年最多两次，不为"看着干净"强推
- 强推后在 README 顶部记一行日期和原因
