# 大文件登记表（BINARIES.md）

规矩三：单文件入库上限 5 MB，超了必须登记在这里；超过 50 MB 一律禁止入库，没有例外。判据是"每台机器构建时是否必然需要"，不是"以后可能有用"。

每次发版用 SOP 第③节的体积闸门核对，超出本表五个的就是有东西混进来了。

| 路径 | 体积 | 为什么必须入库 | 何时复审 |
|---|---|---|---|
| `CoreELEC-cpm/packages/mediacenter/kodi-theme-modv2/files/fonts/NotoSansCJKsc-Regular.otf` | 15.7 MB | 中文字形，构建必需（R60 换的开源字体） | R70 |
| `CoreELEC-cpm/packages/devel/pgs-ocr-model/files/ppocrv5-mobile-rec-int8.onnx` | 9.0 MB | 字幕 OCR 模型，功能依赖 | R70 |
| `CoreELEC-cpm/packages/mediacenter/kodi-theme-modv2/files/media/Textures.xbt` | 8.8 MB | 皮肤贴图编译产物，改贴图后须重生成 | 每次改皮肤 |
| `boot_assets/boot-logo-1080-24bit.bmp` | 5.9 MB | 开屏图源，改一次用很久 | 大版本 |
| `CoreELEC-cpm/projects/Amlogic-ce/packages/sysutils/dovi5-prepare/blob/dovi5-blob.ko` | 6 KB | DV 预编译 blob，无源码，唯一的 `*.ko` 例外 | 上游更新时 |

## 已剔除（记录在案，防止回头再入库）

- `dune-firmware/apk/dune-aurora-final.apk`（98.5 MB）：仅作逆向分析对象，镜像不需要，工作区已删；历史 blob 待第三批历史治理剔除。
- 三款受限字体（ArialUnicodeMS / Geomancy / hemi head）：R60 已从源码树与全部历史剔除，换为 OFL 字体。

## 上游自带、不动

- `packages/multimedia/libaacs/KEYDB.cfg`（63.7 MB）、内核 `0001-patch-v2.6.31-next-2009092{4,5}.diff`（60 MB × 2）：属上游 CoreELEC 结构，剔除会导致与上游 rebase 冲突，保留。
