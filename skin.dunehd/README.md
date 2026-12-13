# skin.dunehd（自研皮肤 · 历史保留）

**当前状态**：自研皮肤已于 R10 下线。镜像里的默认皮肤是 `skin.estuary.modv2`（源码在 `CoreELEC-cpm/packages/mediacenter/kodi-theme-modv2/`），本项目所有 beta 版本均用它。

**这份目录还有没有用**：只用于 `scripts/deploy.sh` 的 U 盘部署方式 A（`cp -r skin.dunehd → /storage/.kodi/addons/skin.dunehd`）。日常构建（`CoreELEC-cpm/scripts/build-dune-dual`）不读取本目录。

**防呆**：
- 改界面字体、贴图、角标、中文，**去 `CoreELEC-cpm/packages/mediacenter/kodi-theme-modv2/`**，改这里不会进镜像。
- 两份皮肤源（`skin.dunehd/` 与 `build-custom/packages/skin.dunehd/`）内容高度重合，其中 `fonts/OpenSans-Light.ttf`（4.3 MB）各存一份；不要只改其中一份就以为生效。
- 本目录保留仅为兼容旧的 U 盘部署流程与历史回溯，不是构建输入。
