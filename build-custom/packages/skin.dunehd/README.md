# build-custom/packages/skin.dunehd（构建注入层 · 历史保留）

**当前状态**：自研皮肤已于 R10 下线，当前镜像默认皮肤是 `skin.estuary.modv2`（源码在 `CoreELEC-cpm/packages/mediacenter/kodi-theme-modv2/`）。

**是否参与编译**：不参与。当前构建入口 `CoreELEC-cpm/scripts/build-dune-dual` 与根目录 `build.sh` 都不读取 `build-custom/`；镜像里的皮肤由 `kodi-theme-modv2` 包产出。本目录的 `package.mk` 是旧构建注入层的残留。

**防呆**：
- 不要修改本目录指望改变皮肤——不会进镜像。要改皮肤去 `CoreELEC-cpm/packages/mediacenter/kodi-theme-modv2/`。
- 本目录与顶层 `skin.dunehd/` 内容高度重合，`fonts/OpenSans-Light.ttf`（4.3 MB）两份各存一份，改一处不会同步到另一处。
- 保留仅为历史回溯；后续清理窗口会按方案 7.1 处置（构建脚本已不依赖，可安全移除注入层副本）。
