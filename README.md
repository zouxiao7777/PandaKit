<p align="center"><b>简体中文</b>　·　<a href="README.en.md">English</a></p>

<h1 align="center"><picture><source media="(max-width: 600px)" srcset="Docs/readme/workflow-zh-mobile.svg"><img src="Docs/readme/workflow-zh.svg" width="100%" alt="PandaKit 多色打印流程。熊猫模型的 52,998 种颜色简化为 8 色，匹配到 5 种耗材。单独给瓜瓤换色，导出 3MF，在 Bambu Studio 切片后核对 AMS 槽位。"></picture></h1>

<p align="center">
  <a href="https://github.com/zouxiao7777/PandaKit/releases/download/windows-v0.8.103/PandaKit-0.8.103-Windows-x64-Setup.exe"><img src="Docs/readme/download-windows.svg" width="222" alt="下载 PandaKit 0.8.103 · Windows x64"></a>
  <a href="https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.103/PandaKit-0.8.103-macOS-arm64.dmg"><img src="Docs/readme/download-macos.svg" width="222" alt="下载 PandaKit 0.8.103 · macOS Apple silicon"></a>
</p>
<p align="center">
  <a href="#install">安装说明</a> · <a href="#guide">使用指南</a> · <a href="#updates">0.8.103 更新</a> · <a href="https://github.com/zouxiao7777/PandaKit/issues">反馈</a>
</p>

## 西瓜瓤怎么变成粉色了？

PandaKit 是为 **Bambu Studio** 做的多色打印工具。点一下模型上的瓜瓤，就能找到它用的那卷料。换一卷，马上能在模型上看到变化。

从左往右看，原贴图里的瓜瓤是鲜红色，简化到 **8 色** 后依然是红的。最右边这张图换成了手头 **5 种耗材** 的预览，匹配到瓜瓤的是 **4 号粉色 PLA**。

![同一只熊猫，从左到右依次是原贴图、8 色目标和匹配到的 5 种单色耗材。第三张图的瓜瓤变成了粉色。](Docs/screenshots/panda/overview-zh.webp)

想保留熊猫舌头上的粉色？用[局部选取](#select)单独选中瓜瓤，再换上红色耗材。手边没有合适的红色，也可以[用几卷料调出新颜色](#mix)，把配方存进 3MF。

## 发送前，看看 AMS 会用哪一卷

换好颜色，还要看打印机准备用哪一卷。下面是这只熊猫的另一次切片预览。把鼠标移到瓜瓤上，左右两幅图会指向同一个位置。左边是项目色，右边是当前 AMS 槽位登记的颜色。

![打印前双窗核对。瓜瓤对应项目耗材 6，发送窗口映射到槽 4，右图呈现粉色。](Docs/screenshots/panda/pointer-zh.webp)

这次，**项目里的 6 号红色** 指向了 **登记为粉色的 4 号槽**。发现颜色不对，可以在发送前[核对并调整槽位](#check)。Windows 版请在 Studio 的发送窗口里改槽。

<a id="安装和打开工程"></a>
<a id="install"></a>

## 安装与更新

| 系统 | 安装 PandaKit 0.8.103 |
| --- | --- |
| Windows 10 1809 及以上、Windows 11（x64） | [下载 EXE](https://github.com/zouxiao7777/PandaKit/releases/download/windows-v0.8.103/PandaKit-0.8.103-Windows-x64-Setup.exe)，运行安装程序，从开始菜单打开 PandaKit。[Windows 指南](https://github.com/zouxiao7777/PandaKit/blob/windows-v0.8.103/Windows/README.md) · [校验值](https://github.com/zouxiao7777/PandaKit/releases/tag/windows-v0.8.103) |
| macOS 14 及以上（Apple 芯片） | [下载 DMG](https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.103/PandaKit-0.8.103-macOS-arm64.dmg)，打开 **PandaKit Installer**，点 **安装 PandaKit**。[Mac 版说明](https://github.com/zouxiao7777/PandaKit/releases/tag/v0.8.103) |

Mac 版使用临时签名，未经 Apple 公证。首次打开可能提示无法验证开发者。自动操作 Studio 和读取发送窗口需要相应的辅助功能、录屏权限。授权步骤见下方。

<details>
<summary><strong>Mac 安装、授权、更新与工作台</strong></summary>

## 安装、更新与工作台

1. 在 **Apple 芯片 Mac、macOS 14 或更高版本**上，下载并打开 DMG，运行 **PandaKit Installer**，点 **安装 PandaKit**。安装位置是 `~/Applications/PandaKit.app`，同一个安装器也可更新或卸载。[下载 PandaKit-0.8.103-macOS-arm64.dmg](https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.103/PandaKit-0.8.103-macOS-arm64.dmg) · [v0.8.103 发布说明](https://github.com/zouxiao7777/PandaKit/releases/tag/v0.8.103)
   **PandaKit 0.8.103**随包提供内置引擎，新安装默认使用它。安装时可选择 Blender，也可在首页的「3D渲染引擎」中切换。选择 Blender 后，PandaKit 会检查已有的 Blender 4.5+，缺少时可取消安装提示。

2. 此版本使用临时签名，未经 Apple 公证。macOS 首次打开可能提示无法验证开发者。辅助功能用于操作 Studio 的保存和槽位选择，录屏用于读取发送窗口的耗材卡与画布选区。在工作台点 **添加系统授权**，可分别查看两项权限，红色的「未授权」表示该项还需在 macOS 系统设置中开启。打开授权面板或从系统设置切回面板时，PandaKit 会检查录屏权限并同步工作台状态。也可以点录屏这一行的 **刷新** 立即复查。两项都开启后，工作台按钮显示 **已完成系统授权**。更新后，macOS 可能要求重新授权。
3. **0.8.44 起**可在工作台左下角点 **检查更新**，也可在应用菜单的 **软件更新** 中开启自动下载与安装。**0.8.45 起**，旁边的 **下载源** 默认先连 GitHub，连接失败时依次尝试 `gh-proxy.com` 和 `ghproxy.net`，也可手动指定。Sparkle 会验证更新清单与更新包的签名。[正式版更新订阅](https://github.com/zouxiao7777/PandaKit/blob/main/Updates/stable.xml)
4. 打开 **PandaKit 工作台**，选择正在运行的 Studio 项目、最近 10 个项目或磁盘上的 3MF。也可以新建空白项目。圆形箭头刷新列表，Studio 图标打开所选文件或切回对应窗口。地球仪切换简体中文和 English。同名项目可用进程号区分。从工作台或 Studio 打开工具，都会回到同一个 PandaKit 实例。

![工作台选中“吃西瓜的熊猫-PandaKit演示”，下方可切换语言、检查更新和选择下载源](Docs/screenshots/panda/workspace-zh.webp)

悬浮工具条也能打开配色和自动保存。拖动熊猫移动工具条，点箭头收起，在 PandaKit 菜单栏图标里切换显示。进入发送窗口后，盘面缩略图上方会出现单独的 **核对配色** 按钮。自行构建 Studio 的用户还可以把命令加入「文件」菜单。[Studio 菜单接入说明](https://github.com/zouxiao7777/PandaKit/blob/main/Integrations/AppKit/README.md)

![Studio 悬浮工具条，自动保存按钮显示每 5 分钟](Docs/screenshots/panda/toolbar-zh.webp)

</details>

<a id="studio-services"></a>
<details>
<summary><strong>Mac 快捷入口 · 从 Bambu Studio 的「服务」打开</strong></summary>

在官方 Bambu Studio 中点一下要操作的项目窗口，打开 **Bambu Studio → 服务 → PandaKit** 即可进入首页，再选择导入配色、调整对象配色、打印核对或自动保存。可以在 **系统设置 → 键盘 → 键盘快捷键 → 服务** 中为 PandaKit 首页指定快捷键。

进入配色编辑器后，还可以[只改瓜瓤、果皮或整个对象](#select)，或[用已有卷料调出新颜色并导出 3MF](#mix)。

</details>

<a id="guide"></a>

## 使用指南

第一次试用，可以把[灯塔 OBJ](https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Examples/Harbor-Light/Harbor-Light.obj) 和[配套 MTL](https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Examples/Harbor-Light/Harbor-Light.mtl) 放在同一个文件夹，再打开「导入并配色」。已经有上过色的 3MF？直接从「修改已有项目」开始。

以下截图以 macOS 为例。[Windows 安装与操作说明](https://github.com/zouxiao7777/PandaKit/blob/windows-v0.8.103/Windows/README.md)

<a id="import"></a>
<details>
<summary><strong>导入模型 · 贴图、支持格式与颜色简化</strong></summary>

## 从带贴图的 OBJ 开始

1. 打开 **导入并配色**，将 OBJ 拖入窗口或点 **选择文件**。本例把 `吃西瓜的熊猫-原模型.obj`、它引用的 `.mtl` 与 `熊猫3d模型_basecolor.jpg` 放在同一目录。换用自己的模型时，保持 MTL 中的贴图相对路径有效。
2. 导入后，左上角显示源文件名和路径，点 **更换模型** 可换文件。在 **目标项目** 中可切换运行中的 Studio 项目，列表显示 **已保存** 或 **未保存**。界面语言在工作台首页切换。
3. PandaKit 在这份 OBJ 上读到 **1,972,557 个三角面、52,998 种面颜色**。在 **简化颜色** 把 **目标色数** 调为 **8**，点 **应用简化**，观察眼圈、西瓜籽和瓜皮条纹。可用滑块或输入框指定 1–32 色，也可选 **自动色数**。边界平滑度和小色块合并阈值在色数下方。参数与上次应用的值不同时，**应用简化** 变为深色。点 **取消调整** 可恢复上次应用的整组参数。
4. 将光标放在想查看的模型细节上，按住右键拖动或用触控板双指滑动，即可绕该点旋转视角。按住 Shift 再右键拖动或双指滑动可平移，鼠标中键拖动也可平移。滚轮或双指捏合可缩放。各窗格共享视角。可在双图与三图、左右与上下布局间切换，拖动分隔条给模型或列表留出空间。鼠标停在预览中时，按 Tab 在 **3D 浏览** 和 **选取颜色** 间切换。

![熊猫原贴图和 8 色简化结果；眼圈、西瓜籽、红瓤与两种绿色瓜皮仍可分辨](Docs/screenshots/panda/simplify-zh.webp)

手边没有带贴图的模型时，也可以把仓库里的灯塔 OBJ 和 MTL 下载到同一文件夹，从导入步骤练习。[示例 OBJ](https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Examples/Harbor-Light/Harbor-Light.obj) · [配套 MTL](https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Examples/Harbor-Light/Harbor-Light.mtl)

内置引擎读取 OBJ（含 MTL 和基础色贴图）、GLB/glTF、PLY 和 STL。STL 通常只含几何。两个引擎共用 3MF/AMF 读取器和 Studio 3MF 配色编辑器。普通 3MF 支持基础材质和颜色组；纹理或复合材质 3MF 请先在 Studio 导入并保存项目。FBX、SVG 使用 Blender，STEP/STP 另需 Open CASCADE。[STEP 组件安装脚本](https://github.com/zouxiao7777/PandaKit/blob/main/Components/BambuObjectColorMatch/setup-step.sh)

</details>

<a id="match"></a>
<details>
<summary><strong>匹配耗材 · 从项目或打印机读取颜色</strong></summary>

## 用项目里的耗材匹配

点 **下一步 · 匹配耗材**，在 **耗材来源 → 从 3MF 读取耗材** 选择 `吃西瓜的熊猫-PandaKit演示.3mf`。这份 H3C 项目有 **12 个耗材条目**，含一项已有混色。默认先推荐单色，8 个目标色在本例中共用了 **5 种单色耗材**。例如占表面积 7.0% 的瓜瓤红 `#F21A13` 匹配到 **4 号粉色 PLA Basic** `#F55A74`。点这一行的耗材下拉框即可改选，右侧模型会随之更新。

![耗材匹配页并排显示 8 色目标和耗材效果，右侧逐行列出面积、编号、名称和色值](Docs/screenshots/panda/match-zh.webp)

耗材还可取自运行中的项目、已连接打印机或内置 P1S PLA 示例色卡。读取设备耗材需要 Studio 已登录、设备在线及本机的网络插件。设备列表不可用时，可尝试 **Studio 当前设备**。来自 3MF 的耗材编号属于项目，发送时对应的 AMS 槽号在打印核对页读取。

</details>

<a id="select"></a>
<details>
<summary><strong>局部换色 · 分开同色区域、细线和接缝</strong></summary>

## 只改模型的一部分

在 **对象配色** 中打开 **选择项目对象**，弹窗的宽和高各占当前窗口的一半。对象名称过长时会换行，可在列表中纵向滚动。

在 **3D 浏览** 中，圆点标出模型上的对应位置。单击模型与单击列表中的颜色行有相同的筛选效果。点到已保存的局部颜色对象时，优先定位该对象。点预览内的 **全部颜色** 即可恢复完整模型。

点预览左下角的 **选取颜色**，可以按全局颜色、连通表面或整个对象选择。下表的面数取自熊猫示例截图。

| 方式 | 如何操作 | 在熊猫上看到的结果 |
| --- | --- | --- |
| **全局选取** | 点目标预览里的红色瓜瓤，列表定位到对应的颜色行。 | 所有归入这一红色的表面一起高亮，共 **119,102 个三角面**。[看全局选取截图](Docs/screenshots/panda/global-zh.webp) |
| **局部选取** | 开启 **仅选择同色**，将鼠标停在瓜瓤上预览边界。点一下加入选区，再点 **保存颜色对象**。 | 示例中选了 **100,770 个面**。保存后多出第 9 行，可独立配耗材。[看保存后的局部颜色行](Docs/screenshots/panda/region-zh.webp) |
| **对象选取** | 点整个模型或 **按名称选择**，再保存。多对象模型可一次勾选多个。 | 这份 OBJ 只有一个命名网格，熊猫和西瓜一起被选中。每个已选对象各有一行，可悬停立方体图标查看快照。[看对象选取截图](Docs/screenshots/panda/objects-zh.webp) |

在 **局部选取 → 选取方式** 下拉菜单中选择一种方式，默认 **按颜色范围**。滑块下方显示快捷键。指针放在预览区，按住 **⌘**（Windows 为 **Ctrl**）向上滚动增大数值，向下滚动减小数值。旁边的 **已选区域** 显示当前选区包含几个彼此分开的连通区块。

**显示边缘** 默认开启。关闭后会隐藏选区的动态虚线，保留选区填色。

开启 **预上色** 后，可从已有目标色、项目耗材色或自选颜色中选色。「目标打印颜色」窗格实时显示选区的预选色。原模型和匹配耗材窗格用常规高亮标出同一选区，方便对照。确认选区时保存目标色；点 **取消** 可放弃本次修改。

| 想选到的范围 | 调整方法 |
| --- | --- |
| 选取接近光标处颜色的相连表面 | 选择 **按颜色范围**。主光标在哪个窗格，就取该处的原模型色、目标打印色或匹配耗材色。开启 **仅选择同色** 后，原模型窗格限于同一简化色组，目标和耗材窗格限于相同色值。**色差判定** 从 **1（精细）** 到 **100（宽泛）**，数值越大，允许的色差越大。 |
| 顺着曲面扩大选区，或在细小分界处停住 | 选择 **按表面边界**。将 **边界判定** 滑向 **清晰**，选区更容易在折角处停下；滑向 **平滑**，则可跨过更大的折角。选区沿共边逐面扩展，同一平面上的不同颜色也能一起选中。 |
| 手动圈定细节或跨颜色涂抹 | 选择 **按手动涂抹**，在模型表面拖动半透明蓝球。接触的三角面会预先高亮。**球体大小** 从 **1（小）** 到 **500（大）**，单位是模型外接球直径的千分之一。一次拖画可一次撤销。在模型表面按住 Shift 涂抹即可擦除。右键拖动可随时旋转视角。 开启 **探查缝隙**，可选中在笔刷内占比低于设定值的连续小色块。 |
| 沿着细线或缝隙选取 | 选择 **引导选取**。用 **选取笔** 画出目标，用 **保护笔** 标出两侧，调整 **扩选范围**，确认预览后加入选区。 |

在 **排除色** 中从列表多选原色，或直接在模型上取色，后续选取会跳过这些颜色。清空排除色会保留当前选区。双击已保存的区域名称或点铅笔可改名，名称随 3MF 保存。

左键追加区域，Shift + 左键扣除。按住 **⌘**（Windows 为 **Ctrl**）再左键点击，即可反选命中的区域，同时取消已选的面、加入此前未选的面。暂时切回 **3D 浏览** 会暂存并隐藏选区，此时可以应用简化或进入下一步。回到 **选取颜色** 即可继续。草稿支持撤销、重做和重置。新旧区域重叠时，可以仅保存非重叠部分，也可以把重叠部分从原区域移到新区域或正在编辑的区域。

![熊猫原示例中局部选区的边界](Docs/screenshots/panda/local-zh.webp)

颜色列表的 **颜色匹配** 标题与 **简化颜色** 同级。点标题栏的 **多选颜色对象** 时，当前选中的可合并颜色对象会自动勾选。继续勾选其他行后，可在 **采用颜色** 菜单按区域名、目标色和耗材识别要保留的对象。点颜色列表下方的空白处或 **全部颜色** 可清除筛选。列表支持锁定和删除，整个对象的耗材分配将覆盖已有表面配色时会请你确认。底栏的 **撤销对象操作** 和 **重做对象操作** 在简化、匹配两步共用。

</details>

<a id="mix"></a>
<details>
<summary><strong>混色与渐变 · 调配颜色，导出可编辑的 3MF</strong></summary>

## 调配颜色，导出可编辑的 3MF

打开 **启用混色** 时，选 **仅启用** 可保留当前分配，再手动选择或创建混色。选 **启用并进行自动匹配** 会用包含混色的候选耗材执行一次自动匹配。**使用官方混色套装** 会补齐官方 PLA Palette 的五种基色；若此前关闭了混色，也会开启并给出同样的选择。

要让一个颜色对象沿打印高度变色，在该行的耗材菜单底部点 **添加混色渐变耗材**。选两种兼容的基料，设置底部、顶部配比，或在曲线上加点调整中段。选择 **各零件独立渐变**，不同高度的零件会各自走完整条渐变。点 **创建并匹配** 后，**匹配耗材颜色** 窗格会立即在模型表面显示渐变，导出的 3MF 会保存可在 Bambu Studio 中编辑和切片的配方。

新建配方默认使用 **双色渐变**。曲线横轴是颜色比例，纵轴是高度位置。左右拖动端点调配比，上下拖动中间控制点调高度。需要三个或更多色标时，手动切换到 **多色渐变 Beta**。多色渐变目前为实验功能。受拓竹官方切片算法限制，实际渐变效果可能不稳定，请按需尝试。已有的多色配方会保留全部色标。在多色模式中，左右拖动端点可直接改变当前区间的起止配比，区间高度和控制点数量保持不变。各区间的配比独立设置。点击曲线可添加控制点。相邻两行选用同一耗材时，两行之间保持纯色。

点 **添加颜色** 继续增加色标。**高度分位** 从底部 0 到顶部 100。将鼠标悬停在色条上，拖动抓手调整分区边界，**平均分布** 让各段等高。上下拖动颜色行可以换序，分位与区间曲线留在原位。点区间按钮或总色条选中一段，曲线旁的竖向色条会放大显示这一段。**高度范围** 可选整个对象或各零件独立。

双色渐变沿用 Studio 原生渐变。多色渐变按每层的高度从曲线取值，在相邻两种耗材的固定混色配比中选择最接近的一档，并把取整误差带到下一层。每个区间独立计算。完整导出时，如果剩余混色槽足够，12.5% 到 87.5% 之间的配比间隔会细化到 6.25 个百分点。此过程保持原层高。

默认首尾使用纯色。想延长纯蓝区间，可将红 → 蓝 → 金设为红 → 蓝 → 蓝 → 金。点 **两端纯色** 可保留当前区间的中间控制点，只恢复首尾纯色。点 **恢复默认渐变** 可重置整条曲线。手动设置的混色端点会保留。双色渐变的原生混色曲线中间控制点限于 10% 至 90%。过短的区间、倾斜表面和高对比配色仍可能出现条纹。

在 Mac 上用“导入并配色”为模型匹配多段渐变后，点 **另存 3MF**。如果打印配置支持更小的层高，可以在保存对话框勾选 **精细渐变**。它会按显示的层高重新计算走线，整盘首层保持原值，其余层变细，打印时间和换料次数可能增加。默认不勾选。向已有项目添加模型时不会改动其层高。

更新旧配方时，请在 PandaKit 打开 **编辑渐变配方**，点 **保存并匹配**，再另存 3MF。Studio 的“准备”页显示各档混色的代表色。切片后在“预览”页选“耗材丝”查看实际走线。修改层高或模型尺寸后，请重新导出并切片。

选红瓤那一行，再点 **手动调配**。基料列表用带编号的色块显示耗材。选两种基料时，拖动滑块调整比例；选三种时，在三角图里把点拖向要增加的基料。三个百分比合计为 100%。本例的一个配方是 **5 号黄 45% + 8 号白 15% + 10 号玫红 40%**，预览色为珊瑚色 `#D76E4C`。点 **创建并匹配** 将配方用于选中的颜色对象。

![瓜瓤红的三基料配方，包括每个耗材编号、比例和珊瑚色结果](Docs/screenshots/panda/mix-zh.webp)

OBJ 没有固有长度单位。在底部确认 **模型高度**，本例取 **100 mm**，点 **另存 3MF**。重新读入导出文件，可恢复 8 个目标色、单独保存的瓜瓤局部选区及混色分配。也可用 **添加到当前项目** 把新对象交给目标 Studio 项目；需要独立承载混色配方时，按钮会切换为 **保存并打开混色项目**。

</details>

<a id="edit"></a>
<details>
<summary><strong>修改已有项目 · 保留原来的 3MF 表面涂色</strong></summary>

## 修改已经涂好的项目

1. 先在 Studio 保存可编辑的 3MF 并选中对象，打开 **调整选择对象配色**。编辑器顶部先显示 **当前项目** 的文件名、路径和 **更换项目**，再显示 **当前所选对象**。点击对象名称或数量可重新勾选。从 Studio 进入时，弹窗会勾选能识别的当前选区。项目只有一个可编辑对象时，该对象默认勾选。核对缩略图和名称，点 **确定** 开始配色。多个对象的选区无法唯一匹配时，可手动勾选。手动选择对象无需录屏权限。
2. 打开熊猫的演示 3MF 后，编辑器直接进入耗材匹配，读出已有对象 **组合体** 和表面涂色。可以返回简化步骤。本例将原先使用 **4 号粉色** 的表面改为 **6 号红色 PLA Sparkle**；预览里可以看到这是熊猫嘴边的一小块粉色。[看这次改动的部位](Docs/screenshots/panda/edited-zh.webp)
3. 选 **另存项目副本** 保留两版，或先保存 Studio 中的改动，再选 **保存回项目**。写回会在原文件旁建立备份。对于已打开并绑定的项目，PandaKit 在原 Studio 窗口载入新配色，随后可重新切片。Mac 端通过辅助功能调用 Studio 的「最近的项目」，其中须有当前项目的完整路径。若磁盘已写入但窗口载入中断，可点 **在原窗口重试载入**。本例另存的副本重新读入后，该颜色行恢复为 6 号。

如果编辑期间 Studio 项目发生变化，可先点 **另存当前配色…** 保留可编辑的副本，再点 **重新载入项目**。

![重新打开 Studio 项目，在组合体上核对原有耗材分配与表面涂色](Docs/screenshots/panda/existing-zh.webp)

</details>

<a id="check"></a>
<details>
<summary><strong>打印前核对 · 从切片定位到 AMS 槽位</strong></summary>

## 在发送打印前核对 AMS

1. 在 Studio **切片单盘**，再点 **打印单盘**。授权齐全时，**发送打印任务** 窗口第一次打开，模型缩略图上方就会出现 **核对配色** 按钮。点它进入，也可从工作台打开 **打印配色核对**。左侧按切片的项目色显示外表面路径，右侧在读取发送任务后按当前选定的槽色显示。
2. 熊猫项目在 Bambu Studio 2.9.1.70 的发送窗口中显示第 1 盘预计 **9 小时 59 分**。PandaKit 从同盘切片读出 **618 层、高 123.60 mm**，从该窗口识别出 **8 张耗材卡**。下图中，3 号绿色项目耗材映射到登记为橙色的 **槽 3**，7 号黑色耗材映射到深蓝色的 **槽 6**。右侧按这些槽位登记的颜色绘制。
3. 保持发送窗口打开，点 **读取耗材**。将鼠标移到瓜瓤上，两幅图会同步标出对应位置。右键拖动绕光标下的表面点旋转，Shift + 右键拖动平移，滚轮缩放。切到 **查看颜色** 后，点击表面即可定位项目耗材与 AMS 槽位。
4. 点一张耗材卡，两边只显示用到它的部位，点 **全部颜色** 恢复。蓝色标签标出明显色差。悬停可查看耗材名称、色号和余量。只打开离线切片时，右侧会等待槽位数据。[同一项目的离线切片](Docs/screenshots/panda/slice-zh.webp)

[查看双窗核对截图](Docs/screenshots/panda/pointer-zh.webp)

这张截图用 v0.8.47 重新读取了同一盘切片和保存的发送窗口截图。鼠标指向瓜瓤时，底部显示 **耗材 6 → 槽 4**，可对照项目的暗红色和槽位的粉色。演示验证了槽色读取，改槽写回需要实时发送窗口。[当时的实时核对画面](Docs/screenshots/panda/print-check-zh.webp)

**Windows 用户请在 Studio 发送窗口中改槽。**

**Mac 版改槽。** 点耗材卡下方的铅笔，查看当前任务允许的槽位、线盘余量和 Studio 提供的喷嘴信息。灰色项不可选，**刷新** 会重读候选。选槽后点 **确定** 先看效果，**保存** 将映射写回此次发送任务，**关闭** 放弃本次更改。如果提示任务或槽位已变化，先回到对应盘的发送窗口再重新读取。

</details>

<a id="autosave"></a>
<details>
<summary><strong>自动保存 · 为每个 Studio 项目设置间隔</strong></summary>

## 为项目设置自动保存

新项目先在 Studio 手动保存一次。打开 **自动保存**，在顶部下拉菜单选择正在运行的熊猫项目。点 **刷新** 重读列表，点 **打开当前项目** 切回所选 Studio 窗口。要单独设置该项目的定时保存，勾选 **启用项目定时保存**，输入 **5 分钟** 并点 **确定**。再次打开可看到已保存的间隔，悬浮工具条也会显示「每 5 分」。可按分钟或小时输入，范围为 1 分钟至 30 天。未单独设置的项目沿用原默认间隔。**立即保存项目** 对当前目标执行 Studio 的保存命令。对话框打开或正在输入时，定时保存会推迟。**取消** 或关闭面板可放弃本次设置改动。

![工作台自动保存面板，已启用每 5 分钟保存，并提供立即保存按钮](Docs/screenshots/panda/autosave-zh.webp)

</details>

<a id="updates"></a>

## 0.8.103 更新

- **选取细节**。用引导选取分离缝隙和细线，排除不想改的颜色，边涂边看配色效果。
- **沿高度渐变**。默认使用双色渐变。手动切换到多色渐变 Beta 可增加色标，连续两次选择同一耗材就能留出纯色段。
- **保护项目**。Studio 项目发生变化时可另存当前配色。修复了多盘项目共用网格时，编辑一盘可能导致其他盘丢失实体的问题。

[macOS 发布说明](https://github.com/zouxiao7777/PandaKit/releases/tag/v0.8.103) · [Windows 发布说明](https://github.com/zouxiao7777/PandaKit/releases/tag/windows-v0.8.103) · [升级说明、演示步骤与逐版记录](https://github.com/zouxiao7777/PandaKit/blob/main/Docs/upgrade-0.8.103.zh-CN.md)

<a id="build"></a>
<details>
<summary><strong>开发者 · 源码构建、测试与打包</strong></summary>

## 从源码构建

在 Apple 芯片 Mac 上安装 Xcode 或 Command Line Tools，使用支持 ScreenCaptureKit 的近期 macOS SDK。在仓库根目录运行以下命令。

```sh
./build.sh
open build/Development.noindex/PandaKit.app
./Tests/test.sh
node --test Components/BambuObjectColorMatch/Tests/test_*.js
```

构建机需安装 uv，并运行 `uv python install 3.12.13`。首次构建会准备固定版本的 NumPy、Pillow 和 trimesh。终端用户直接使用随包运行时。

```sh
export PANDAKIT_ENGINE_DIR="$PWD/build/Development.noindex/PandaKit.app/Contents/Resources/Engine"
build/Development.noindex/PandaKit.app/Contents/Resources/Runtime/bin/python3 -B -m unittest discover -s Components/BambuObjectColorMatch/Tests
./Scripts/package.sh --adhoc
```

正式版依次运行 `./Scripts/package.sh --adhoc-stable` 和 `./Scripts/publish-update.sh --adhoc-stable`，将签名清单同步到正式与测试订阅。维护测试版时，打包后用 `./Scripts/publish-update.sh --adhoc` 和本机钥匙串中的更新密钥签名。将配套的 `*-update.zip` 上传到对应 GitHub Release，再同步测试订阅。预发布只更新测试订阅。[发布脚本](https://github.com/zouxiao7777/PandaKit/blob/main/Scripts/publish-update.sh) · [测试订阅](https://github.com/zouxiao7777/PandaKit/blob/main/Updates/testing.xml)

</details>

---

PandaKit 由 Zou Xiao 开发，使用 MIT 许可证。色料混合模型保留 Justin Hayes 的 MIT 声明。[许可证](https://github.com/zouxiao7777/PandaKit/blob/main/LICENSE) · [作者](https://github.com/zouxiao7777)
