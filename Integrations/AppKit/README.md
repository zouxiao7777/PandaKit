# Studio「文件」菜单

组件在 macOS 版 Studio 的「文件」菜单中增加两个分组。「PandaKit-配色管理」包含导入并配色和调整所选对象配色。下方的「PandaKit-实用功能」包含自动保存和打印配色核对。每条命令向同一个 PandaKit 应用传递当前 Studio 进程。

旧自动保存保留原有子菜单、开关、已设间隔、立即保存操作及目标对象。旧子菜单稍后注册也能被识别。如果该宿主原先没有自动保存，组件会提供「自动保存 → 设置与立即保存…」，调用套件自带的自动保存。卸载助手后，组件会移除自己添加的项目。

## Studio 源码接入

将 `PandaKit-Studio-2.9.1.70-file-menu.patch` 应用到官方源码标签 `v02.09.01.70`，按 Studio 的 macOS 构建流程构建即可。完整补丁包含菜单代码、编辑器接入点、构建配置和许可证。

```sh
git apply --check /path/to/PandaKit-Studio-2.9.1.70-file-menu.patch
git apply /path/to/PandaKit-Studio-2.9.1.70-file-menu.patch
```

在 PandaKit 源码根目录执行 `python3 Integrations/AppKit/export-patch.py` 可以重新生成补丁。`Tests/test.sh` 检查菜单顺序、三个命令路由、中英文、自动保存原有项目和状态、重复刷新、菜单重建及卸载清理。

## 官方发行版

PandaKit 0.8.48 起，可在官方 Studio 的 **Bambu Studio → 服务** 直接打开四个工具。菜单用「PandaKit 配色管理」和「PandaKit 实用工具」前缀区分功能，操作对象为当前 Studio 工程。悬浮工具条和发送窗口中的「核对配色」也可使用。官方 Studio 2.9.1.70 的原生「文件」分组需要在宿主构建时接入本目录的组件。
