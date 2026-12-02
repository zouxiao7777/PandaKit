# PandaKit

[English](README.en.md) · [安装与更新](#install) · [Bambu Studio 服务菜单](#studio-services) · [macOS 0.8.55 安装包](https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.55/PandaKit-0.8.55-macOS-arm64.dmg) · [Windows 0.8.55 x64 安装包](https://github.com/zouxiao7777/PandaKit/releases/download/windows-v0.8.55/PandaKit-0.8.55-Windows-x64-Setup.exe) · [问题反馈](https://github.com/zouxiao7777/PandaKit/issues)

Windows 10（1809 或更高版本）和 Windows 11 x64 用户可运行上方安装包，从开始菜单打开 PandaKit。Windows 0.8.55 支持模型配色、3MF 对象编辑、打印配色核对和 Studio 工程自动保存。核对后如需改槽，在 Studio 发送窗口中操作。下文按 macOS 0.8.55 的界面介绍。[Windows 安装与使用](https://github.com/zouxiao7777/PandaKit/blob/windows-v0.8.55/Windows/README.md) · [Windows 发布说明与校验值](https://github.com/zouxiao7777/PandaKit/releases/tag/windows-v0.8.55)

> 🐼「我从小的梦想就是拍张彩色照片」

拓竹推出 H3C、P3C 这两款多头打印机后，用几种颜色一次打完整个模型方便多了。我想，像下面这只抱着西瓜的熊猫，以后会越来越常见。

我在 Mac 上用 Bambu Studio 配色时，总想直接点一下瓜瓤，看看这块红色配的是哪卷料。模型预览里没法这样选颜色，碰上面数多的模型，转个角度也会卡顿。于是我做了 PandaKit。有了它，我可以在模型上点选颜色，换一卷耗材，当场看看效果。

从左到右看瓜瓤，原贴图是鲜红色，简化成 8 色后仍然是红的，配到手头最接近的单色耗材就成了粉色。

![同一只熊猫的三图对照，从左至右为原贴图、8 个目标色、实际匹配到的 5 种单色耗材](Docs/screenshots/panda/overview-zh.webp)

<a id="studio-services"></a>
## 从 Bambu Studio 的「服务」打开 PandaKit

在 Mac 上安装 PandaKit 0.8.55 后，在官方 Bambu Studio 中点一下要操作的工程窗口，然后打开屏幕顶部的 **Bambu Studio → 服务**。点选下表中的分组，PandaKit 会在鼠标旁弹出菜单，再点具体命令。

| 服务分组 | 弹出菜单中的命令 |
| --- | --- |
| **PandaKit-通用** | [首页](#install) |
| **PandaKit-颜色管理** | [导入并配色](#import)、[调整选择对象配色](#edit) |
| **PandaKit-实用工具** | [打印核对](#check)、[自动保存](#autosave) |

PandaKit 未运行时，点选分组会启动它。要换工程，先点另一个工程窗口。要为分组设置快捷键，在 **系统设置 → 键盘 → 键盘快捷键 → 服务** 中查找分组名称。[0.8.48 旧版服务菜单截图](Docs/screenshots/services-menu-zh.png)

进入配色编辑器后，还可以[只改瓜瓤、果皮或整个对象](#select)，或[用已有卷料调出新颜色并导出 3MF](#mix)。

<a id="安装和打开工程"></a>
<a id="install"></a>
## 安装、更新与工作台

1. 在 **Apple 芯片 Mac、macOS 14 或更高版本**上，下载并打开 DMG，运行 **PandaKit Installer**，点 **安装 PandaKit**。安装位置是 `~/Applications/PandaKit.app`，同一个安装器也可更新或卸载。[下载 PandaKit-0.8.55-macOS-arm64.dmg](https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.55/PandaKit-0.8.55-macOS-arm64.dmg) · [v0.8.55 发布说明](https://github.com/zouxiao7777/PandaKit/releases/tag/v0.8.55)
2. 此版本使用临时签名，未经 Apple 公证。macOS 首次打开可能提示无法验证开发者。辅助功能用于操作 Studio 的保存和槽位选择，录屏用于读取发送窗口的耗材卡与画布选区。在工作台点 **添加系统授权**，可分别查看两项权限，红色的「未授权」表示该项还需在 macOS 系统设置中开启。两项都开启后，工作台按钮显示 **已完成系统授权**。更新后，macOS 可能要求重新授权。
3. **0.8.44 起**可在工作台左下角点 **检查更新**，也可在应用菜单的 **软件更新** 中开启自动下载与安装。**0.8.45 起**，旁边的 **下载源** 默认先连 GitHub，连接失败时依次尝试 `gh-proxy.com` 和 `ghproxy.net`，也可手动指定。Sparkle 会验证更新清单与更新包的签名。[正式版更新订阅](Updates/stable.xml)
4. 打开 **PandaKit 工作台**，选择正在运行的 Studio 工程、最近 10 个工程或磁盘上的 3MF。也可以新建空白工程。圆形箭头刷新列表，Studio 图标打开所选文件或切回对应窗口。地球仪切换简体中文和 English。同名工程可用进程号区分。从工作台或 Studio 打开工具，都会回到同一个 PandaKit 实例。

![工作台选中“吃西瓜的熊猫-PandaKit演示”，下方可切换语言、检查更新和选择下载源](Docs/screenshots/panda/workspace-zh.webp)

悬浮工具条也能打开配色和自动保存。拖动熊猫移动工具条，点箭头收起，在 PandaKit 菜单栏图标里切换显示。进入发送窗口后，盘面缩略图上方会出现单独的 **核对配色** 按钮。自行构建 Studio 的用户还可以把命令加入「文件」菜单。[Studio 菜单接入说明](Integrations/AppKit/README.md)

![Studio 悬浮工具条，自动保存按钮显示每 5 分钟](Docs/screenshots/panda/toolbar-zh.webp)

<a id="import"></a>
## 从带贴图的 OBJ 开始

1. 安装带内置 Python 的 macOS 桌面版 Blender。打开 **导入并配色**，将 OBJ 拖入窗口或点 **选择文件**。本例把 `吃西瓜的熊猫-原模型.obj`、它引用的 `.mtl` 与 `熊猫3d模型_basecolor.jpg` 放在同一目录。换用自己的模型时，保持 MTL 中的贴图相对路径有效。
2. 导入后，左上角显示源文件名和路径，点 **更换模型** 可换文件。在 **目标工程** 中可切换运行中的 Studio 工程，列表显示 **已保存** 或 **未保存**。界面语言在工作台首页切换。
3. PandaKit 在这份 OBJ 上读到 **1,972,557 个三角面、52,998 种面颜色**。在 **简化颜色** 把 **目标色数** 调为 **8**，点 **应用简化**，观察眼圈、西瓜籽和瓜皮条纹。可用滑块或输入框指定 1–32 色，也可选 **自动色数**。边界平滑度和小色块合并阈值直接显示在色数下方。
4. 拖动模型旋转，鼠标滚轮缩放，触控板双指平移、捏合缩放。各窗格共享视角。可在双图与三图、左右与上下布局间切换，拖动分隔条给模型或列表留出空间。鼠标停在预览中时，轻按 ⌘ 在 **3D 浏览** 和 **选取颜色** 间切换。

![熊猫原贴图和 8 色简化结果；眼圈、西瓜籽、红瓤与两种绿色瓜皮仍可分辨](Docs/screenshots/panda/simplify-zh.webp)

手边没有带贴图的模型时，也可以把仓库里的灯塔 OBJ 和 MTL 下载到同一文件夹，从导入步骤练习。[示例 OBJ](Examples/Harbor-Light/Harbor-Light.obj) · [配套 MTL](Examples/Harbor-Light/Harbor-Light.mtl)

还支持 GLB/glTF、PLY、FBX、STL，以及部分 3MF、AMF 和 SVG。模型能读到哪些颜色取决于文件提供的材质、贴图或顶点色。STEP/STP 还需 Open CASCADE，有 uv 的源码环境可运行安装脚本。自动保存与打印配色核对可独立使用。[STEP 组件安装脚本](Components/BambuObjectColorMatch/setup-step.sh)

<a id="match"></a>
## 用工程里的耗材匹配

点 **下一步 · 匹配耗材**，在 **耗材来源 → 从 3MF 读取耗材** 选择 `吃西瓜的熊猫-PandaKit演示.3mf`。这份 H3C 工程有 **12 个耗材条目**，含一项已有混色。默认先推荐单色，8 个目标色在本例中共用了 **5 种单色耗材**。例如占表面积 7.0% 的瓜瓤红 `#F21A13` 匹配到 **4 号粉色 PLA Basic** `#F55A74`。点这一行的耗材下拉框即可改选，右侧模型会随之更新。

![耗材匹配页并排显示 8 色目标和耗材效果，右侧逐行列出面积、编号、名称和色值](Docs/screenshots/panda/match-zh.webp)

耗材还可取自运行中的工程、已连接打印机或内置 P1S PLA 示例色卡。读取设备耗材需要 Studio 已登录、设备在线及本机的网络插件。设备列表不可用时，可尝试 **Studio 当前设备**。来自 3MF 的耗材编号属于工程，发送时对应的 AMS 槽号在打印核对页读取。

<a id="select"></a>
## 只改模型的一部分

在 **3D 浏览** 中，鼠标显示为系统箭头。单击模型与单击列表中的颜色行有相同的筛选效果。点到已保存的局部颜色对象时，优先定位该对象。点预览内的 **全部颜色** 即可恢复完整模型。

点预览左下角的 **选取颜色**，可以按全局颜色、连通表面或整个对象选择。下表的面数取自熊猫示例截图。

| 方式 | 如何操作 | 在熊猫上看到的结果 |
| --- | --- | --- |
| **全局选取** | 点目标预览里的红色瓜瓤，列表定位到对应的颜色行。 | 所有归入这一红色的表面一起高亮，共 **119,102 个三角面**。[看全局选取截图](Docs/screenshots/panda/global-zh.webp) |
| **局部选取** | 开启 **仅选择同色**，将鼠标停在瓜瓤上预览边界。点一下加入选区，再点 **保存颜色对象**。 | 示例中选了 **100,770 个面**。保存后多出第 9 行，可独立配耗材。[看保存后的局部颜色行](Docs/screenshots/panda/region-zh.webp) |
| **对象选取** | 点整个模型或 **按名称选择**，再保存。多对象模型可一次勾选多个。 | 这份 OBJ 只有一个命名网格，熊猫和西瓜一起被选中。每个已选对象各有一行，可悬停立方体图标查看快照。[看对象选取截图](Docs/screenshots/panda/objects-zh.webp) |

局部选取的两个滑块可以单独调整。在模型上使用滚轮时，当前数值会短暂显示在鼠标旁。

| 想选到的范围 | 调整方法 |
| --- | --- |
| 只选接近点击处原色的表面 | 把 **色差判定** 拉向 **精细**。拉向 **粗略** 可容许更大的色差。也可按住 **Shift** 滚动。 |
| 顺着曲面扩大选区，或在细小分界处停住 | 把 **分界判定** 拉向 **平滑** 可跨过更大的相邻色差和折角。拉向 **清晰** 会在较弱的边界停住。也可按住 **Option**（Windows 为 **Alt**）滚动。 |

左键追加区域，右键扣除。按住 **⌘**（Windows 为 **Ctrl**）再左键点击，即可反选命中的区域，同时取消已选的面、加入此前未选的面。暂时切回 **3D 浏览** 会隐藏选区，回到 **选取颜色** 即可继续。草稿支持撤销、重做和重置。新旧局部区域重叠时，可保留原区域或覆盖重叠部分。

![熊猫原示例中局部选区的边界](Docs/screenshots/panda/local-zh.webp)

颜色列表的 **颜色匹配** 标题与 **简化颜色** 同级。点标题栏的 **多选颜色对象** 可勾选多行进行合并，筛选后也可在这里点 **全部颜色**。列表支持锁定和删除，整个对象的耗材分配将覆盖已有表面配色时会请你确认。底栏的 **撤销对象操作** 和 **重做对象操作** 在简化、匹配两步共用。

<a id="mix"></a>
## 调配颜色，导出可编辑的 3MF

打开 **启用混色**，选红瓤那一行，再点 **手动调配**。本次编辑器给出的一个配方是 **5 号黄 45% + 8 号白 15% + 10 号玫红 40%**，显示色为珊瑚色 `#D76E4C`。可以改选两到三种兼容基料、调整比例，再点 **创建并匹配**。**使用官方混色套装** 可按机型载入 PLA Palette 基料。界面颜色用于比较方案，实物还受卷料、光泽和打印设置影响。

![瓜瓤红的三基料配方，包括每个耗材编号、比例和珊瑚色结果](Docs/screenshots/panda/mix-zh.webp)

OBJ 没有固有长度单位。在底部确认 **模型高度**，本例取 **100 mm**，点 **另存 3MF**。重新读入导出文件，可恢复 8 个目标色、单独保存的瓜瓤局部选区及混色分配。也可用 **添加到当前工程** 把新对象交给目标 Studio 工程；需要独立承载混色配方时，按钮会切换为 **保存并打开混色工程**。

<a id="edit"></a>
## 修改已经涂好的工程

1. 先在 Studio 保存可编辑的 3MF 并选中对象，打开 **调整选择对象配色**。编辑器顶部先显示 **当前项目** 的文件名、路径和 **更换项目**，再显示 **当前所选对象**。点击对象名称或数量可重新勾选。单个可编辑对象会直接载入，多个对象优先使用 Studio 选区，无法识别时可按名称选择。手动选择对象无需录屏权限。
2. 打开熊猫的演示 3MF 后，编辑器直接进入耗材匹配，读出已有对象 **组合体** 和表面涂色。可以返回简化步骤。本例将原先使用 **4 号粉色** 的表面改为 **6 号红色 PLA Sparkle**；预览里可以看到这是熊猫嘴边的一小块粉色。[看这次改动的部位](Docs/screenshots/panda/edited-zh.webp)
3. 选 **另存工程副本** 保留两版，或先保存 Studio 中的改动，再选 **保存回工程**。写回会在原文件旁建立备份。到 Studio 重新打开更新后的 3MF 并重新切片。本例另存的副本重新读入后，该颜色行恢复为 6 号。

![重新打开 Studio 工程，在组合体上核对原有耗材分配与表面涂色](Docs/screenshots/panda/existing-zh.webp)

<a id="check"></a>
## 在发送打印前核对 AMS

1. 在 Studio **切片单盘**，再点 **打印单盘**。授权齐全时，**发送打印任务** 窗口第一次打开，模型缩略图上方就会出现 **核对配色** 按钮。点它进入，也可从工作台打开 **打印配色核对**。左侧按切片的工程色显示外表面路径，右侧在读取发送任务后按当前选定的槽色显示。
2. 熊猫工程在 Bambu Studio 2.9.1.70 的发送窗口中显示第 1 盘预计 **9 小时 59 分**。PandaKit 从同盘切片读出 **618 层、高 123.60 mm**，从该窗口识别出 **8 张耗材卡**。下图中，3 号绿色工程耗材映射到登记为橙色的 **槽 3**，7 号黑色耗材映射到深蓝色的 **槽 6**。右侧按这些槽位登记的颜色绘制。
3. 保持发送窗口打开，点 **读取耗材**。在 **3D 浏览** 或 **查看颜色** 模式，把鼠标移到左图的瓜瓤上。左图显示系统箭头，右图同一位置显示圆点。把鼠标移到右图时，圆点就出现在左图。鼠标移出预览或停在工具按钮上，圆点会消失。切到 **查看颜色** 后，点模型还能定位该处的工程耗材与槽位。
4. 点一张耗材卡，两边只显示用到它的部位，点 **全部颜色** 恢复。蓝色标签标出明显色差。悬停可查看耗材名称、色号和余量。只打开离线切片时，右侧会等待槽位数据。[同一工程的离线切片](Docs/screenshots/panda/slice-zh.webp)

![v0.8.47 双窗核对，右图的圆点标出左图鼠标对应的位置，下方显示工程耗材和对应槽位](Docs/screenshots/panda/pointer-zh.webp)

上图用 v0.8.47 重新读取了同一盘切片和保存的发送窗口截图。鼠标指向瓜瓤时，底部显示 **耗材 6 → 槽 4**，可对照工程的暗红色和槽位的粉色。演示验证了槽色读取，改槽写回需要实时发送窗口。[当时的实时核对画面](Docs/screenshots/panda/print-check-zh.webp)

**如何改槽。** 点耗材卡下方的铅笔，查看当前任务允许的槽位、线盘余量和 Studio 提供的喷嘴信息。灰色项不可选，**刷新** 会重读候选。选槽后点 **确定** 先看效果，**保存** 将映射写回此次发送任务，**关闭** 放弃本次更改。如果提示任务或槽位已变化，先回到对应盘的发送窗口再重新读取。

<a id="autosave"></a>
## 为工程设置自动保存

新工程先在 Studio 手动保存一次。在熊猫工程打开 **自动保存**，勾选 **启用工程定时保存**，输入 **5 分钟** 并点 **确定**。再次打开可看到已保存的间隔，悬浮工具条也会显示「每 5 分」。可按分钟或小时输入，范围为 1 分钟至 30 天。**立即保存工程** 对当前目标执行 Studio 的保存命令。对话框打开或正在输入时，定时保存会推迟。**取消** 或关闭面板可放弃本次设置改动。

![工作台自动保存面板，已启用每 5 分钟保存，并提供立即保存按钮](Docs/screenshots/panda/autosave-zh.webp)

<a id="build"></a>
## 从源码构建

在 Apple 芯片 Mac 上安装 Xcode 或 Command Line Tools，使用支持 ScreenCaptureKit 的近期 macOS SDK。在仓库根目录运行以下命令。

```sh
./build.sh
open build/Development.noindex/PandaKit.app
./Tests/test.sh
node --test Components/BambuObjectColorMatch/Tests/test_*.js
```

配色引擎的测试使用 Blender 内置 Python 和 NumPy。将下面的 Python 路径换成本机版本。临时签名打包输出在 `dist/adhoc/`。

```sh
export PANDAKIT_ENGINE_DIR="$PWD/build/Development.noindex/PandaKit.app/Contents/Resources/Engine"
/Applications/Blender.app/Contents/Resources/5.2/python/bin/python3.13 -B -m unittest discover -s Components/BambuObjectColorMatch/Tests
./Scripts/package.sh --adhoc
```

正式版依次运行 `./Scripts/package.sh --adhoc-stable` 和 `./Scripts/publish-update.sh --adhoc-stable`，将签名清单同步到正式与测试订阅。维护测试版时，打包后用 `./Scripts/publish-update.sh --adhoc` 和本机钥匙串中的更新密钥签名。将配套的 `*-update.zip` 上传到对应 GitHub Release，再同步测试订阅。预发布只更新测试订阅。[发布脚本](Scripts/publish-update.sh) · [测试订阅](Updates/testing.xml)

PandaKit 由 Zou Xiao 开发，使用 MIT 许可证。色料混合模型保留 Justin Hayes 的 MIT 声明。[许可证](LICENSE) · [作者](https://github.com/zouxiao7777)
