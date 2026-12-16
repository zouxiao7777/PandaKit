# PandaKit for Windows

[稳定版 Windows 0.8.103 安装包 / Stable installer](https://github.com/zouxiao7777/PandaKit/releases/download/windows-v0.8.103/PandaKit-0.8.103-Windows-x64-Setup.exe) · [发布说明与 SHA-256 / Release notes and checksum](https://github.com/zouxiao7777/PandaKit/releases/tag/windows-v0.8.103)

PandaKit 0.8.103 随包提供内置轻量引擎。使用内置引擎可以离线完成 OBJ、GLB/glTF、PLY、STL 导入与项目配色。FBX 和 SVG 使用可选的 Blender。

## 安装和使用

1. 在 Windows 10（1809 或更高版本）或 Windows 11 x64 上运行安装包，从开始菜单打开 **PandaKit**。安装到当前用户目录，可通过 Windows 的「已安装的应用」卸载。安装器会检查「设置」指定的程序、PATH、系统和当前用户安装目录。首次安装默认使用内置引擎。选择 Blender 时可复用已安装的 Blender 4.5 或更高版本，缺少时可下载安装经 SHA-256 校验的官方版本。再次安装会沿用已保存的引擎选择。安装包未做 Authenticode 代码签名，SmartScreen 可能会提示发布者未知。
2. 三维视图需要 WebGL 2。如果远程桌面或虚拟机显示 WebGL 不可用，在「设置」中启用软件三维渲染，然后重新启动 PandaKit。
3. **导入模型并配色**。拖入模型，简化颜色，在三维预览中按颜色、局部区域或对象选择（在「选取方式」下拉菜单中选择「按颜色范围」「按表面边界」「按手动涂抹」或「引导选取」。色差从 1（精细）到 100（宽泛），边界从 1（严格）到 100（平滑）。「仅选择同色」位于「按颜色范围」内。拖动蓝色球形笔刷可选取接触面，球径为模型外接球直径的 1‰ 至 500‰。按 Tab 切换浏览与选色，右键拖动可绕光标下的模型表面点旋转，Shift + 右键或中键拖动平移，Shift + 左键减选。按住 Ctrl 向上滚动可增大数值，向下滚动可减小数值，「已选区域」显示独立区块数），再匹配单色或混色耗材。选择「添加混色渐变耗材」可设置双色渐变。手动切换至「多色渐变 Beta」可增加色标，重复相邻耗材可保留纯色区间。受拓竹官方切片算法限制，多色渐变效果可能不稳定，请按需尝试。可使用示例耗材，也可从已保存的 Studio 项目读取。导出的 3MF 可以重新编辑或用 Studio 打开。3MF、AMF 和已切片文件可直接读取。内置引擎支持 OBJ、STL、GLB、glTF 和 PLY。OBJ 的 MTL 和贴图、glTF 的外部资源需保留原有相对路径。SVG 和 FBX 使用 Blender。可在首页底部切换引擎，选择 Blender 后可查看状态、重试下载或选择已有的 `blender.exe`。导入需要 Blender 的文件时也会打开同一窗口，安装成功后继续导入刚才的文件。STEP/STP 还需要在设置中选择装有 `cadquery-ocp` 的 Python。
4. **编辑 3MF 项目对象**。选择已经在 Bambu Studio 保存的项目，从工作台选中的 Studio 项目进入时，先核对默认勾选的对象，再点「确定」。多对象时需要 Studio 提供可识别的选中行，也可按缩略图和名称手动勾选。可以另存副本，或写回并刷新已绑定的 Studio 项目窗口。写回会检查文件是否已被其他程序修改，并在项目旁生成「调色前」备份。
5. **读取 AMS 耗材**。在编辑器的耗材来源中选择「连接局域网打印机」，填写设备 LAN IP、序列号、机型和 LAN 访问码。需要打印机允许局域网状态读取，并安装含打印机证书和机型预设的 Bambu Studio。访问码只在当次读取时使用。若设备仅允许云连接，可使用 Studio 项目中保存的耗材列表。
6. **打印配色核对**。打开 `.gcode` 或已切片的 `.gcode.3mf`，选择打印盘，点「核对耗材卡」。可选 Studio 的发送窗口，或打开该盘的完整截图。PandaKit 会尝试从耗材卡采样线盘颜色。请对照发送窗口确认槽号和颜色，然后对比外表面路径或导出核对图。实际打印槽位请在 Studio 发送窗口中修改。
7. **自动保存**。先在 Studio 手动保存一次 3MF，在「自动保存」下拉菜单切换正在运行的项目，可刷新列表、设置间隔、立即保存或打开选中的 Studio 窗口。使用自定义菜单的 Studio 版本在该项目位于前台时接受定时保存。切换到其他项目、编辑文字或打开模态对话框时会推迟。PandaKit 运行期间可通过悬浮工具栏打开这些工具。

## Installation and use

Run the x64 installer on Windows 10 version 1809 or later, or Windows 11. Launch **PandaKit** from Start. It installs for the current user and can be removed in Windows Settings. Setup checks the configured executable, PATH, and system and per-user installation folders for Blender 4.5 or later. Fresh installations default to the built-in engine. Select Blender to reuse a compatible installation or download the checksum-verified official release. Subsequent installations reuse your saved engine choice. The installer is unsigned. SmartScreen may display an unknown-publisher warning. The 3D views use WebGL 2. If a virtual machine or Remote Desktop session cannot start WebGL, enable software 3D rendering in Settings and restart PandaKit.

- **Import and match colors** opens the shared color editor with linked 3D views, color simplification, surface and object selection, filament matching and mixing. In local selection, choose By color range, By surface boundary, Manual brush or Guided selection. The blue sphere previews the faces it touches. From the selection dropdown choose a slider. Ctrl + scroll up increases its value and Ctrl + scroll down decreases it. Press Tab to switch modes. Right-drag to orbit around the surface point under the pointer, Shift + right-drag or middle-drag to pan, and Shift-click or Shift-paint to subtract. Selected regions counts connected patches. Gradients default to two colors. Switch to Multi-color Beta for more stops. Repeat a filament to keep an interval solid. Results may vary due to limitations in Bambu Studio’s slicing algorithm. Export a 3MF or open the export in Studio. The built-in engine reads OBJ, STL, GLB/glTF and PLY. Keep referenced materials, textures and glTF buffers at their original relative paths. SVG and FBX require Blender. Use the engine selector at the bottom of Home to switch. For STEP/STP, also select a Python interpreter with `cadquery-ocp` in Settings. Click the Blender status at the bottom of Home to check the detected path, choose an existing installation or install Blender. Opening a file that needs Blender uses the same dialog and resumes the import after installation. The 3MF, AMF and sliced-plate workflows run with the included engine.
- **Recolor objects** opens a saved Studio 3MF. Select objects by thumbnail and name. Save a copy or apply the colors in the bound Studio window with a backup and a concurrent-change check.
- **Connect to a LAN printer** in the filament menu uses the IP address, serial number, model and LAN access code displayed by the printer. Studio supplies the printer CA certificates and installed filament profiles. The access code stays in memory for the request. Use a saved Studio project to supply filaments for a cloud-only printer.
- **Print color check** opens exported G-code or a sliced 3MF. Choose a plate and capture the corresponding Studio send dialog or open a screenshot. Confirm the slot labels and spool colors, compare the exterior toolpaths and export a PNG. Make print-job slot changes in Studio.
- **AutoSave** targets a running Studio project that has been saved as a 3MF. Use the AutoSave dropdown to select a running project. Refresh the list, bring its Studio window forward, or save it immediately. Studio builds with a custom File menu receive their timed save shortcut when the bound window is in the foreground. Saving waits while a dialog or text control has focus.

静默安装可使用 `/TASKS="builtin"` 跳过 Blender，或使用 `/TASKS="blender"` 在缺失时安装。下载或校验失败时，静默安装器返回非零状态，错误记录在 `%TEMP%\PandaKit-Blender-install.log`。Blender 独立安装在当前用户的 `%LOCALAPPDATA%\Programs\Blender Foundation`，卸载 PandaKit 后仍可使用。

For silent deployment, pass `/TASKS="builtin"` to skip Blender or `/TASKS="blender"` to install it when missing. A silent dependency installation failure returns a nonzero status and writes details to `%TEMP%\PandaKit-Blender-install.log`. The downloaded Blender lives under `%LOCALAPPDATA%\Programs\Blender Foundation` and remains available after uninstalling PandaKit.

## Build and verify

Use an x64 Visual Studio developer PowerShell with MSVC, Python 3.12 and Inno Setup 6. From the repository root, run the following commands.

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r Windows/requirements.txt
.\Windows\build.ps1
```

The installer is written to `dist/windows`. CI installs it into a path containing Chinese characters, opens the installed GUI, imports a model, exports and reopens its 3MF, renders a G-code plate, then uninstalls the application. The integration job runs the shared import and mixing tests with the official Windows distributions of Blender and Studio. [Windows build workflow](../.github/workflows/windows.yml)

PandaKit uses dynamically loaded PySide6 and Qt 6.10.2. Their distribution metadata and license notices ship with the application. The corresponding Qt and PySide sources are available from the Qt Project. [Qt sources](https://download.qt.io/archive/qt/6.10/6.10.2/submodules/) · [PySide sources](https://code.qt.io/cgit/pyside/pyside-setup.git/tag/?h=v6.10.2)
