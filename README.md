# PandaKit

[English](README.en.md) · [下载 macOS 版](https://github.com/zouxiao7777/PandaKit/releases/latest) · [问题反馈](https://github.com/zouxiao7777/PandaKit/issues)

PandaKit 是面向 Bambu Studio 的 macOS 配色与工程工具。你可以从 Finder 打开 PandaKit，选择要处理的切片工程，也可以直接在 Studio 当前工程的悬浮工具条里调用它。两个入口共用同一应用、同一配色编辑器和同一套设置。

| 分组 | 功能入口 | 适用时机 |
| --- | --- | --- |
| 配色管理 | 导入并配色 | 把带材质、贴图或顶点色的模型变成可用现有耗材打印的 3MF |
| 配色管理 | 调整所选对象配色 | 修改已有 Studio 工程中一个或多个对象的耗材与表面配色 |
| 实用工具 | 打印配色核对 | 发送打印前检查工程色与实际选定 AMS 槽位是否一致 |
| 实用工具 | 自动保存 | 在编辑过程中定时保存已命名的工程，或手动保存指定工程 |

![使用示例灯塔进行耗材匹配的中文界面](Docs/screenshots/match-zh.png)

## 安装和打开工程

1. 在 Apple 芯片 Mac、macOS 14 或更新版本上打开发布页中的 DMG，运行 **PandaKit Installer**，点 **安装 PandaKit**。应用安装在当前用户的 `~/Applications/PandaKit.app`，再次运行安装器可以更新或卸载。发布包使用本地签名，未经 Apple 公证。
2. 打开 **PandaKit 工作台**，在 **选择一个3MF项目** 下拉框中选择正在运行的工程，或从最近使用的 10 个工程中选择。进程号帮助区分同名和未命名工程。**其他** 分组可从磁盘选择 3MF 或在 Studio 新建空白工程。点 **刷新列表** 获取最新记录，点 **在BambuStudio打开** 将已运行的工程切到前台，或打开所选文件。首页和自动保存设置使用小窗口，配色和打印核对使用屏幕可用区域。首页右下角可查看「关于 PandaKit」。再次启动 PandaKit 或从 Studio 调用功能，都会使用同一个 PandaKit 实例。
3. 在官方 Studio 中使用时，切到目标工程，点浮动工具条上的功能。拖动熊猫把手调整位置，点箭头收起。也可走 **Bambu Studio → 服务 → PandaKit**。菜单栏 PandaKit 可以切换语言、显示或隐藏工具条。在自行构建的 Studio 中可把两个分组直接加入「文件」菜单。[Studio 菜单源码接入](Integrations/AppKit/README.md)
4. 导入模型与对象编辑需要带内置 Python 的 macOS 桌面版 Blender。自动保存和打印核对可以单独使用。支持 OBJ、GLB/glTF、PLY、FBX、STL，以及部分 3MF、AMF、SVG。STEP/STP 需要 Open CASCADE 组件，源码中的 `Components/BambuObjectColorMatch/setup-step.sh` 使用 uv 安装该组件。

![独立工作台、工程选择器和两组命令](Docs/screenshots/workspace-zh.png)

![Studio 中文悬浮工具条](Docs/screenshots/toolbar-zh.png)

## 配色管理

### 导入、简化和三图对照

- 拖入模型或选择文件。使用 OBJ 时，把 MTL 和贴图放在模型引用的位置。可以直接试用仓库里的灯塔模型，请将同目录的 OBJ 和 MTL 一起下载。[Harbor Light 示例](Examples/Harbor-Light)
- 「简化颜色」从原始模型提取颜色，支持自动色数或设定 1–32 个目标色，并可调整平滑和小区域处理。表格显示颜色与表面积占比。先比较原模型和目标颜色，再进入耗材匹配。
- 原模型颜色、目标打印颜色、匹配耗材颜色三个窗格分别标明颜色数，支持双图和三图对照。左右布局默认给列表留出完整显示所需宽度，剩余空间用于模型，可以拖动分隔条或改成上下布局。主工作窗打开时铺满屏幕可用区域，保留普通窗口的标题栏和系统菜单。
- 拖动旋转，触控板双指滑动平移、捏合缩放，多个窗格联动。预览区内可复位视角、切换 3D 浏览与选色，也可在预览上轻按 Command 切换。进入选色后出现对应工具。悬停可查看色名和 HEX。

![原模型与目标打印颜色的简化预览](Docs/screenshots/simplify-zh.png)

### 三种选取方式

| 方式 | 如何选取与保存 |
| --- | --- |
| 全局选取 | 定位目标色对应的表面，对这一组分配耗材。在需要精细区分相同源色的不同位置时，可继续局部选取。 |
| 局部选取 | 按连通区域选择。精度滑块及键盘 + / − 控制范围。「仅选择同色」限制边界。单选随时可切到多选并保留当前选区；本轮多选支持增加、减少、撤销、重做、重置。 |
| 对象选取 | 文件提供对象信息时，可点模型或按名称勾选多个对象。保存后每个模型对象各占一条「模型对象：对象名」，单独分组。悬停立方体图标可查看该对象的快照。 |

单色局部区域保留色名；跨色区域显示「多个颜色@区域N」，悬停彩色盘可查看所含色卡、色名和 HEX。新选区与已有局部区域相交时，可选「覆盖已有」或「保留已有」。局部和全局操作可以覆盖模型对象的表面。重新给整个模型对象分配耗材，若会替换已有表面配色，编辑器会先请你确认。锁定、删除、合并及对象操作撤销可用于整理列表。保存颜色对象只改变耗材匹配关系，目标打印颜色仍按原来的逐面颜色显示。

### 耗材来源与混色

从运行中的 Studio 工程、保存的 3MF、已连接打印机的实料或示例色卡取得耗材。已登记的色名优先显示，缺少登记名时按色值给出通用名称。列表、选单和预览浮层显示耗材号、名称与色值。设备来源使用本机安装的 Studio 网络插件与已登录的连接；设备目录不可用时，可尝试「Studio 当前设备」读取活动打印机报告的槽位。

进入匹配步骤先推荐单色。启用混色可比较两到三种兼容基料的比例，也可按机型补齐官方 PLA Palette 基料，或在「手动调配」中自己选择基料与百分比。写入 3MF 时保存逐面分配与混色配方。实体效果还取决于装入的卷料、光泽与打印设置。

### 调整已有对象并交回 Studio

先在 Studio 保存可编辑工程并选中模型，再调用「调整所选对象配色」。当工程中只有一个可编辑对象且 Studio 没有报告选区时，PandaKit 直接载入该对象。多对象工程优先匹配对象树选区，也可通过 macOS 读取同一 Studio 窗口的画布选区。无法识别选区或名称重复时，应用会展开工程内的对象列表供你勾选，使用此列表无需录屏授权。已有对象从耗材匹配开始，可返回简化步骤。导入的新模型可作为新对象添加到指定工程；编辑已有对象可另存整个工程，或在建立备份后保存回原文件。在 Studio 重新打开更新后的工程并重新切片。

## 实用工具

**打印配色核对。** 在 PandaKit 首页选中已切片的工程，点「实用工具 → 打印配色核对」，即可看到项目配色。也可以从 Studio 的浮动工具条直接打开。Studio 的「发送打印任务」窗口打开后，PandaKit 会自动读取该工程的耗材卡并显示实际槽位。红色叹号表示该耗材尚未分配，核对页会单独标出，并以灰色显示对应区域。在 Studio 补选槽位后预览自动刷新，槽位齐全后即可导出。若 macOS 拒绝录屏，可从核对页进入权限设置，也可导入该盘完整的发送窗口截图。可切换项目配色、AMS 配色与盘面原图，点模型或色块高亮对应耗材，导出 4K 对照图或单张实际配色图。示例中项目耗材 4 映射到黄色 A1、耗材 7 映射到白色 A3。

如果 macOS 拒绝自动读取或有多个候选窗口，点「选择任务窗口…」并在系统选择器中指定这个工程的发送窗口，也可导入该窗口的完整截图。读取会核对切片耗材与预计克重。已在 Studio 2.9.1.70 的 P1S 紧凑耗材卡和 H3C 单口径浅色卡布局上验证。其他布局、被遮挡的卡片或不完整截图可能无法识别。整个核对流程由用户回到 Studio 确认发送。

![从项目色到真实槽位颜色的打印前检查](Docs/screenshots/print-check-zh.png)

**自动保存。** 对新工程先手动保存一次，再设置间隔（1 分钟至 30 天，按分钟或小时输入）。PandaKit 使用辅助功能执行 Studio 现有保存命令，工程正在输入或显示对话框时推迟保存。设置面板也能立即保存当前目标。有旧版自动保存扩展时，会识别其配置与计时，避免同一宿主重复定时保存。

![自动保存的间隔、手动保存与权限状态](Docs/screenshots/autosave-zh.png)

## 从源码构建与验证

在 Apple 芯片 Mac 上安装 Xcode Command Line Tools 或 Xcode，使用支持 ScreenCaptureKit 窗口选择器的近期 macOS SDK。运行以下命令。构建目标须为新路径。

```sh
./build.sh build/PandaKit.app
open build/PandaKit.app
./Tests/test.sh
node --test Components/BambuObjectColorMatch/Tests/test_*.js
```

配色引擎测试使用 Blender 内置 Python 与 NumPy。将下列 Python 路径换成对应 Blender 版本。

```sh
export PANDAKIT_ENGINE_DIR="$PWD/build/PandaKit.app/Contents/Resources/Engine"
/Applications/Blender.app/Contents/Resources/5.2/python/bin/python3.13 -B -m unittest discover -s Components/BambuObjectColorMatch/Tests
./Scripts/package.sh
```

`Sources/` 是应用、单实例入口、工作台和工具条。`Components/` 包含自动保存、配色编辑器和打印核对。`Installer/` 与 `Scripts/package.sh` 生成 DMG、源码 ZIP 及 Studio 源码菜单补丁，产物位于 `dist/`。安装器往返测试可向 `Tests/test.sh` 传入安装包内的 `PandaKit.zip`、版本号，以及可选的旧版 app 路径。

PandaKit 采用 MIT 许可。色料混合模型保留 Justin Hayes 的 MIT 声明，Studio 和 Blender 通过本机安装使用。作者为 Zou Xiao。[许可证](LICENSE) · [作者 @zouxiao7777](https://github.com/zouxiao7777)
