<p align="center"><a href="README.md">简体中文</a>　·　<b>English</b></p>

<h1 align="center"><picture><source media="(max-width: 600px)" srcset="Docs/readme/workflow-en-mobile.svg"><img src="Docs/readme/workflow-en.svg" width="100%" alt="PandaKit workflow. Reduce 52,998 model colors to 8 targets, match 5 filaments, recolor the watermelon flesh, export a 3MF and check AMS slots after slicing in Bambu Studio."></picture></h1>

<p align="center">
  <a href="https://github.com/zouxiao7777/PandaKit/releases/download/windows-v0.8.103/PandaKit-0.8.103-Windows-x64-Setup.exe"><img src="Docs/readme/download-windows.svg" width="222" alt="Download PandaKit 0.8.103 · Windows x64"></a>
  <a href="https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.103/PandaKit-0.8.103-macOS-arm64.dmg"><img src="Docs/readme/download-macos.svg" width="222" alt="Download PandaKit 0.8.103 · macOS Apple silicon"></a>
</p>
<p align="center">
  <a href="#install">Install</a> · <a href="#guide">Guide</a> · <a href="#updates">v0.8.103</a> · <a href="https://github.com/zouxiao7777/PandaKit/issues">Issues</a>
</p>

## Why did the watermelon turn pink?

PandaKit is a multicolor printing tool for **Bambu Studio**. Click the flesh of the watermelon to find the spool assigned to it. Pick another filament and see the change on the model.

Follow the watermelon across the three views. On the left is the original texture. It stays red in the **eight-color** version in the middle. On the right, those colors have been matched to **five filaments** in the project. The closest match for red was **filament 4, pink PLA**.

![Original texture, eight target colors and five matched filaments. The flesh turns pink in the filament preview.](Docs/screenshots/panda/overview-en.webp)

Want to keep the panda’s tongue pink? [Select just the flesh](#select) and assign a red spool. If you don’t have the red you need, [blend a few filaments](#mix) and save the recipe in the 3MF.

## Check which spool the AMS will feed

Even a red project color can be assigned to a pink spool in the send dialog. In this sliced example, point at the watermelon to see the same spot in both previews. The project colors are on the left. The colors registered to the selected AMS slots are on the right.

![The check shows project filament 6 mapped to AMS slot 4, turning the watermelon pink on the right.](Docs/screenshots/panda/pointer-en.webp)

Here, **project filament 6 maps to slot 4**. [Check the assignment](#check) before sending the print. On Windows, change slots in the Studio send dialog.

<a id="install-and-select-a-project"></a>
<a id="install"></a>

## Installation and updates

| System | Install PandaKit 0.8.103 |
| --- | --- |
| Windows 10 version 1809 or later, or Windows 11 (x64) | [Download the EXE](https://github.com/zouxiao7777/PandaKit/releases/download/windows-v0.8.103/PandaKit-0.8.103-Windows-x64-Setup.exe), run the installer and open PandaKit from Start. [Windows guide](https://github.com/zouxiao7777/PandaKit/blob/windows-v0.8.103/Windows/README.md) · [Checksum](https://github.com/zouxiao7777/PandaKit/releases/tag/windows-v0.8.103) |
| macOS 14 or later (Apple silicon) | [Download the DMG](https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.103/PandaKit-0.8.103-macOS-arm64.dmg), open **PandaKit Installer** and choose **Install PandaKit**. [Mac release notes](https://github.com/zouxiao7777/PandaKit/releases/tag/v0.8.103) |

The Mac app is ad-hoc signed and has no Apple notarization. You may see a developer verification warning at first launch. Studio automation uses Accessibility access. Reading the send dialog uses Screen Recording access. See the setup steps below.

<details>
<summary><strong>Mac setup, permissions, updates and workspace</strong></summary>

## Install, update, and choose a project

1. On an **Apple silicon Mac running macOS 14 or later**, download and open the DMG. Launch **PandaKit Installer** and choose **Install PandaKit**. The installer puts the app in `~/Applications/PandaKit.app` and can also update or uninstall it. [Download PandaKit-0.8.103-macOS-arm64.dmg](https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.103/PandaKit-0.8.103-macOS-arm64.dmg) · [v0.8.103 release notes](https://github.com/zouxiao7777/PandaKit/releases/tag/v0.8.103)
   **PandaKit 0.8.103** includes the built-in engine and selects it on fresh installations. Choose Blender during setup or switch engines under **3D rendering engine** on the home screen. Choosing Blender checks for a usable Blender 4.5+ installation and offers a dismissible setup dialog if needed.

2. This release uses ad-hoc signing and has no Apple notarization. macOS may display a developer verification warning on first launch. Accessibility lets PandaKit invoke Studio’s save command and change slot selections. Screen Recording lets it read filament cards and identify selections on the Studio canvas. Open **App permissions** in the workspace to see the two statuses separately. A red **Needs access** marks a permission to enable in macOS System Settings. Opening the permissions panel or switching back to it from System Settings checks Screen Recording access and updates the workspace. Click **Refresh** on the Screen Recording row to check again at any time. Once both are enabled, the workspace button reads **Permissions granted**. macOS may ask again after an update.
3. **Version 0.8.44 and later** can **Check for Updates** from the lower-left corner of the workspace. Automatic download and installation are available under **Software Updates** in the app menu. **Starting with 0.8.45**, the adjacent **Source** control tries GitHub first in automatic mode, then `gh-proxy.com` and `ghproxy.net` on connection failures. You can also select a source manually. Sparkle verifies the signatures on the feed and update archive. [Stable feed](https://github.com/zouxiao7777/PandaKit/blob/main/Updates/stable.xml)
4. In **PandaKit Workspace**, pick a running Studio project, one of the ten recent projects, or a 3MF on disk. You can also start a blank project. The circular arrow refreshes the list. The Studio icon opens the file or brings its window forward. Use the globe to switch between Simplified Chinese and English. Process IDs distinguish running projects with the same name. Opening a tool from Studio or the workspace reuses the same PandaKit instance.

![The workspace with the watermelon panda project selected and controls for language, updates, and download source](Docs/screenshots/panda/workspace-en.webp)

The floating toolbar also opens the color tools and AutoSave. Drag the panda handle to move it, use the arrow to collapse it, and toggle its visibility from the PandaKit menu-bar item. In Studio’s send dialog, a separate **Check colors** button appears above the plate thumbnail. A custom Studio build can add these commands to the File menu. [Studio menu integration](https://github.com/zouxiao7777/PandaKit/blob/main/Integrations/AppKit/README.md)

![Studio toolbar showing the two color commands and a five-minute AutoSave interval](Docs/screenshots/panda/toolbar-en.webp)

</details>

<a id="studio-services"></a>
<details>
<summary><strong>Mac shortcut · Open PandaKit from Bambu Studio’s Services menu</strong></summary>

Click the project window in Bambu Studio, then choose **Bambu Studio → Services → PandaKit** to open the home screen. From there, choose import and color matching, object recoloring, print checks or AutoSave. To assign a shortcut to the home screen, open **System Settings → Keyboard → Keyboard Shortcuts → Services**.

In the color editor, you can also [change just the flesh, rind, or a whole object](#select), or [mix a color from your spools and export a 3MF](#mix).

</details>

<a id="guide"></a>

## User guide

For a first try, save the [Harbor Light OBJ](https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Examples/Harbor-Light/Harbor-Light.obj) and [its MTL](https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Examples/Harbor-Light/Harbor-Light.mtl) in one folder, then open **Import and Match Colors**. Already have a painted 3MF? Start with **Edit a painted project**.

The screenshots use macOS. [Windows installation and usage](https://github.com/zouxiao7777/PandaKit/blob/windows-v0.8.103/Windows/README.md)

<a id="import"></a>
<details>
<summary><strong>Import a model · Textures, formats and color simplification</strong></summary>

## Import a textured OBJ

1. Open **Import and Match Colors**, then drop an OBJ into the window or choose a file. For this example, the OBJ (`吃西瓜的熊猫-原模型.obj`), its referenced `.mtl`, and the base-color image (`熊猫3d模型_basecolor.jpg`) are in the same folder. For other models, preserve the relative texture paths used in the MTL.
2. After import, the editor shows the source filename and path at the top left. Click **Change model** to replace it. Use **Destination** to choose another running Studio project. Each entry is marked **Saved** or **Unsaved**. Change the interface language on the workspace home screen.
3. PandaKit read **1,972,557 triangles and 52,998 face colors** from this OBJ. Under **Simplify colors**, set **Target colors** to **8** and click **Apply simplification**. Check the eye patches, seeds, and rind stripes. Set a count from 1 to 32 with the slider or number field, or choose **Auto count**. Boundary smoothing and the area threshold for merging small patches appear directly below. **Apply simplification** turns dark when a setting differs from the last applied value. **Cancel changes** restores all applied values.
4. Place the pointer on a model detail, then right-drag or slide two fingers on the trackpad to orbit around that point. Hold Shift with either gesture, or middle-drag, to pan. Use the mouse wheel or pinch to zoom. The panes share a camera. Switch between two and three views, choose a stacked or side-by-side layout, or drag the divider. With the pointer over the preview, press Tab to switch between **3D navigation** and **Pick color**.

![Original texture alongside the eight-color target, with dark eye patches, seeds, red flesh, and two greens still visible](Docs/screenshots/panda/simplify-en.webp)

To try the import steps with a model included in the repository, download the Harbor Light OBJ and its MTL into the same folder. [Sample OBJ](https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Examples/Harbor-Light/Harbor-Light.obj) · [Companion MTL](https://raw.githubusercontent.com/zouxiao7777/PandaKit/main/Examples/Harbor-Light/Harbor-Light.mtl)

The built-in engine reads OBJ with MTL and base-color textures, GLB/glTF, PLY and STL. STL usually supplies geometry only. Both engines share the 3MF/AMF reader and Studio project editor. Standard 3MF import supports base materials and color groups. For textured or composite-material 3MF files, first import and save a project in Studio. FBX and SVG use Blender. STEP/STP also requires Open CASCADE. [STEP runtime setup](https://github.com/zouxiao7777/PandaKit/blob/main/Components/BambuObjectColorMatch/setup-step.sh)

</details>

<a id="match"></a>
<details>
<summary><strong>Match filaments · Read colors from a project or printer</strong></summary>

## Match colors to the project’s filaments

Click **Next · Match filaments**, then **Filament source → Load filaments from 3MF** and select `吃西瓜的熊猫-PandaKit演示.3mf`. This H3C project contains **12 filament entries**, including an existing blend. PandaKit starts with single filaments. Here, the eight targets matched to **five distinct single filaments**. The red flesh (`#F21A13`) covers 7.0% of the surface and maps to **filament 4, pink PLA Basic** (`#F55A74`). Choose another filament from that row to see its effect on the model.

![The eight target colors alongside their filament preview, with surface coverage, filament numbers, names, and hex values in the table](Docs/screenshots/panda/match-en.webp)

Other sources include a running project, a connected printer, and the built-in P1S PLA sample palette. Reading printer filaments uses Studio’s network plugin, an active Studio sign-in, and an online printer. If the device directory is unavailable, try **Current Studio printer**. Numbers in a 3MF identify project filaments. Print Color Check reads the actual AMS slots selected for a send task.

</details>

<a id="select"></a>
<details>
<summary><strong>Recolor a region · Isolate patches, fine lines and seams</strong></summary>

## Select just the surface you want

In **Object Color Match**, the project object chooser opens at half the window’s width and height. Long names wrap, and the list scrolls vertically.

In **3D navigation**, dots mark corresponding points in the linked views. Clicking the model filters it just like clicking a color row in the list. A saved local color object takes priority when you click its surface. Click **All colors** inside the preview to show the full model again.

Choose **Pick color** at the lower left to select a global color, a connected surface, or a whole object. The face counts below come from the panda example shown in the screenshots.

| Mode | How to use it | Result on the panda |
| --- | --- | --- |
| **Global selection** | Click the red flesh in the target preview to locate its row. | All **119,102 triangles** assigned to that red light up. [Global selection screenshot](Docs/screenshots/panda/global-en.webp) |
| **Local selection** | Leave **Same color only** on. Hover over the flesh to preview the boundary, click to add the patch, then choose **Save color object**. | The example captured **100,770 faces**. It became a ninth row with its own filament assignment. [Saved region screenshot](Docs/screenshots/panda/region-en.webp) |
| **Object selection** | Click the object or use **Choose by name**, then save the selection. Files with several named objects support multi-select. | This OBJ contains one named mesh, so the panda and watermelon are selected together. Each selected object gets its own row. Hover over its cube icon for a snapshot. [Object selection screenshot](Docs/screenshots/panda/objects-en.webp) |

Under **Local selection**, use the **Selection method** dropdown. The default is **By color range**. Hold **⌘** on macOS or **Ctrl** on Windows and scroll over the preview. Scrolling up increases the active value and scrolling down decreases it. The shortcut appears below the slider. **Selected regions** shows the number of connected patches in the current selection.

**Show edges** is on by default. Turn it off to hide the animated outline and keep the selection fill visible.

Turn on **Preview paint** to choose an existing target color, a project filament color, or a custom color. The target print color pane previews the chosen color on the current selection as you work. The original model and matched filament panes show the same selection with their usual highlight. Confirm the selection to save its target color, or cancel to discard the changes.

| What you want to select | Control |
| --- | --- |
| Connected surfaces close to the color under the pointer | **By color range** samples the original, target or matched filament color in the pane under the main pointer. **Same color only** limits the original pane to one simplified group and the target and filament panes to the same displayed color. Set **Color tolerance** from **1 (Fine)** to **100 (Broad)**. A higher value includes a wider range of colors. |
| A broad stretch of surface, or a patch bounded by a subtle edge | In **By surface boundary**, move **Boundary sensitivity** toward **Sharp** to stop at smaller folds or toward **Smooth** to cross larger folds. The selection grows across shared edges within this angle, including differently colored faces on the same plane. |
| Paint details by hand | Select **Manual brush** and drag the translucent blue sphere across the surface. The preview highlights the triangles it touches. Set its diameter to **1–500 thousandths** of the model’s bounding sphere diameter. Undo reverses one stroke. Hold Shift and paint to erase. Right-drag anywhere to orbit. Enable **Find gaps** to pick small connected patches below the specified share of the brush area. |
| Separate a narrow detail from its surroundings | Choose **Guided selection**. Mark the detail with **Include** and the sides with **Protect**. Adjust **Growth range**, then add the preview to the selection. |

Use **Exclude colors** to skip original colors you select from the list or sample on the model. Clearing the exclusions keeps the current selection. Double-click a saved region name or click its pencil to rename it. The 3MF stores the name.

Left-click to add a patch, hold **⌘** on macOS or **Ctrl** on Windows and click to toggle it, or Shift-click to subtract. Toggling a patch removes its selected faces and adds its unselected faces. Switching to **3D navigation** pauses the selection while you inspect the model, apply simplification or move to the next step. Switch back to **Pick color** to resume. You can undo, redo, or reset a draft. When regions overlap, save only the unshared area or move the overlap into the new region or the region being edited.

![Outline of the local selection in the original panda example](Docs/screenshots/panda/local-en.webp)

The list has a **Color matching** heading at the same level as **Simplify colors**. Choose **Select color objects** in the heading row to start with the currently selected eligible row checked. Check more rows, then use the region name, target color, and filament shown under **Use color** to identify the object to keep. Click the blank space below the color rows or choose **All colors** to clear a filter. Rows can also be locked or deleted. PandaKit asks before assigning a filament to a whole object with existing surface paint. **Undo object change** and **Redo object change** in the footer share one history across simplification and matching.

</details>

<a id="mix"></a>
<details>
<summary><strong>Mix colors and gradients · Export an editable 3MF</strong></summary>

## Mix a color and export an editable 3MF

Turning on **Enable color mixing** gives you a choice. Enable it alone to keep your assignments and select or create blends manually, or run automatic matching once with blended filaments included. **Use official mixing kit** adds any missing colors from the five PLA Palette bases. If mixing was off, you get the same choice.

To vary a color object along its print height, open its filament menu and choose **Add gradient mixed filament**. Pick two compatible bases, set the bottom and top ratios, and add points to shape the transition. Choose **Each part independently** to span the full gradient on parts of different heights. **Create and assign** immediately updates the model in the matched-filament pane. The exported 3MF carries the editable gradient recipe into Bambu Studio for slicing.

New recipes start in **Two colors** mode. Drag an endpoint horizontally to adjust the color ratio or an interior point vertically to change its height. For three or more stops, switch to **Multi-color Beta**. Multi-color gradients are experimental. Results may vary due to limitations in Bambu Studio’s slicing algorithm. Try this mode as needed. Existing multi-color recipes retain every stop. In this mode, drag either endpoint horizontally to change the starting or ending ratio for that interval. The interval heights and number of points stay the same. Set each interval independently. Click the curve to add a point. Assign the same filament to consecutive stops for a solid interval.

Choose **Add color** for more stops. Height runs from 0 at the bottom to 100 at the top. Hover over the color bar and drag a handle to move a boundary, or choose **Space evenly**. Drag a color row to reorder the filaments while keeping heights and interval curves in place. Click an interval button or the full color bar to select an interval. The vertical bar beside the curve previews that interval. Under **Height range**, choose the whole object or each part independently.

Two-color gradients use Studio’s native gradient. For multi-color gradients, PandaKit samples the curve at each layer, selects a fixed mix of the two neighboring filaments and carries the rounding error to the next layer. Each interval starts fresh. When enough mix slots are available, full exports use 6.25 percentage point steps between 12.5% and 87.5%. This keeps the configured layer height.

Both ends default to solid colors. Repeat the blue stop in red → blue → gold to extend the solid blue interval. Choose **Solid ends** to restore pure endpoints while keeping the interior points of the selected interval. **Reset gradient** restores the entire curve. Manually set mixed endpoints keep their ratios. In two-color mode, interior points are limited to 10% through 90%. Short intervals, sloping surfaces and high-contrast colors can still show stripes.

On Mac, after assigning a multi-stop gradient in Import and Match, choose **Save 3MF**. If the print profile supports a finer layer height, the save dialog offers **Fine gradient**. It recalculates the transitions at the displayed height for the whole plate, keeping the original first layer. Print time and filament changes may increase. This option is off by default. Adding a model to an existing project preserves its layer height.

To update an older recipe, open **Edit gradient recipe** in PandaKit, choose **Save and match**, then save a new 3MF. Studio shows a representative color for each mix in Prepare. After slicing, choose Filament in Preview to inspect the actual toolpaths. Export and slice again after changing model size or layer height.

Select the red flesh and open **Edit recipe**. Choose the bases from the numbered color swatches. Drag the slider for two filaments or drag the point toward a base in the triangle for three. The percentages add up to 100%. One recipe for this project was **45% yellow (filament 5), 15% white (8), and 40% magenta (10)**, shown as coral (`#D76E4C`). Click **Create and assign** to apply it to the selected color object.

![Three base filaments and their percentages in the recipe editor alongside the resulting coral swatch](Docs/screenshots/panda/mix-en.webp)

OBJ coordinates have no inherent length unit. Check **Model height** at the bottom, enter **100 mm** as in this example, and choose **Save 3MF as**. Reopening the export restored the eight target colors, the separately saved flesh region, and the blend assignments. **Add to current project** hands a new object to the selected Studio project. When the blend needs its own project, the action changes to **Save and open mixed project**.

</details>

<a id="edit"></a>
<details>
<summary><strong>Edit a painted project · Work with existing 3MF surface colors</strong></summary>

## Edit a painted Studio project

1. Save an editable 3MF in Studio, select an object, and open **Recolor Selected Object**. The editor header first shows **Current project** with its filename, path, and **Change project** button, followed by **Selected objects**. Click the object name or count to change the selection. When launched from Studio, the chooser checks the objects it can identify in the current selection. A sole editable object is checked automatically. Review the selection and click **Confirm**. If several objects cannot be distinguished, choose them manually. The chooser shows a thumbnail and name for each object. Manual selection works without Screen Recording access.
2. Open the panda’s demo 3MF. The editor starts at filament matching with the saved assembly (`组合体`) and its existing surface paint. You can also return to simplification. In this example we changed the surfaces assigned to **filament 4, pink**, to **filament 6, red PLA Sparkle**. The preview isolates the small pink area by the panda’s mouth. [See the edited area](Docs/screenshots/panda/edited-en.webp)
3. Choose **Save project copy** to keep both versions. To update the source, save any pending Studio edits first, then choose **Save to project**. PandaKit keeps a backup alongside the source on write-back. For a project bound to an open Studio window, PandaKit loads the saved colors in that same window. You can then slice it again. On macOS, allow Accessibility access and keep the file in Studio’s Recent Projects menu. If the file was saved and the window refresh was interrupted, choose **Retry in original window**. Reopening the copy in this example confirmed that the edited row now uses filament 6.

If the project changes in Studio, use **Save current colors as…** to keep an editable copy before you choose **Reload project**.

![Reopened Studio assembly in the object editor, with its saved surface paint and existing project filament assignments](Docs/screenshots/panda/existing-en.webp)

</details>

<a id="check"></a>
<details>
<summary><strong>Check a print · Trace a sliced surface to its AMS slot</strong></summary>

## Check AMS assignments before sending

1. In Studio, choose **Slice plate**, then **Print plate**. With the required permissions enabled, **Check colors** appears above the model thumbnail the first time the send dialog opens. Click it, or open **Print Color Check** from the PandaKit workspace. The left pane draws the exterior toolpaths in project colors. After reading the send dialog, the right pane uses the slot colors selected for that task.
2. In Bambu Studio 2.9.1.70, the send dialog for plate 1 of the panda project estimated **9 h 59 min**. PandaKit read **618 layers and a height of 123.60 mm** from the matching slice and **eight filament cards** from the dialog. Look at the rind and ears below. Green project filament 3 maps to **slot 3**, registered as orange. Black project filament 7 maps to **slot 6**, registered as dark blue. The right pane shows those registered colors.
3. Leave the send dialog open and click **Read filaments**. Move over a surface to locate it in both views. Right-drag to orbit around that point, Shift + right-drag to pan, and scroll to zoom. In **Inspect color**, click a surface to identify its project filament and AMS slot.
4. Click a filament card to isolate its surfaces in both panes. Click **All colors** to restore the full model. A blue badge flags a color difference. Hover for the filament name, color code, and remaining level. If you open a slice on its own, the right pane waits for slot data. [Offline slice of the same project](Docs/screenshots/panda/slice-en.webp)

[View the linked previews](Docs/screenshots/panda/pointer-en.webp)

This v0.8.47 preview uses the same sliced plate and its saved send-dialog screenshot. With the pointer over the flesh, the footer reads **Filament 6 → Slot 4** and shows the project’s dark red beside the slot’s pink. This example verifies the slot colors. Writing a change requires a live Studio send dialog. [Original live color check](Docs/screenshots/panda/print-check-en.webp)

**On Windows, change slots in the Studio send dialog.**

**Changing a slot on Mac.** Click the pencil below the filament card to see the available slots, spool levels, and nozzle information from Studio. Disabled choices are gray. **Refresh** reads the candidates again. Select a slot and confirm to preview the change. **Save** writes the mapping back to the current send dialog. **Close** discards pending changes. If PandaKit reports that the job or slot has changed, return to the matching plate’s send dialog and read the filaments again.

</details>

<a id="autosave"></a>
<details>
<summary><strong>AutoSave · Choose an interval for each Studio project</strong></summary>

## Set an AutoSave interval

Save a new Studio project manually once. Open **AutoSave** and choose the running panda project from the dropdown. Click **Refresh** to update the list or **Open current project** to return to its Studio window. To schedule saves for this project, check **Enable timed project saving**, enter **5 minutes**, and click **OK**. Reopening the panel shows the saved interval, and the toolbar reads “every 5 min.” Intervals range from 1 minute to 30 days, entered in minutes or hours. Projects without individual settings use the previous default schedule. **Save project now** invokes Studio’s save command for the target project. Scheduled saves wait while a dialog is open or you are entering text. **Cancel** or closing the panel discards pending changes to the settings.

![AutoSave enabled at five-minute intervals, with the manual save action available](Docs/screenshots/panda/autosave-en.webp)

</details>

<a id="updates"></a>

## What’s new in 0.8.103

- Use **Guided selection** to separate fine details, exclude colors from a selection and preview a new color as you paint.
- Start with a **two-color gradient**. Switch to **Multi-color Beta** to add more stops. Repeat a filament at neighboring heights to keep that band solid.
- Save your current colors separately if the 3MF changes in Studio. Editing one plate now preserves shared geometry on other plates.

[macOS release notes](https://github.com/zouxiao7777/PandaKit/releases/tag/v0.8.103) · [Windows release notes](https://github.com/zouxiao7777/PandaKit/releases/tag/windows-v0.8.103) · [Upgrade guide and demos (Chinese)](https://github.com/zouxiao7777/PandaKit/blob/main/Docs/upgrade-0.8.103.zh-CN.md)

<a id="build"></a>
<details>
<summary><strong>Developers · Build, test and package PandaKit</strong></summary>

## Build from source

On an Apple silicon Mac, install Xcode or the Command Line Tools with a recent macOS SDK supporting ScreenCaptureKit. Run these commands from the repository root.

```sh
./build.sh
open build/Development.noindex/PandaKit.app
./Tests/test.sh
node --test Components/BambuObjectColorMatch/Tests/test_*.js
```

Build machines need uv and its managed standalone Python (`uv python install 3.12.13`). The first build prepares the pinned NumPy, Pillow and trimesh wheels. End users receive the runtime in the installer.

```sh
export PANDAKIT_ENGINE_DIR="$PWD/build/Development.noindex/PandaKit.app/Contents/Resources/Engine"
build/Development.noindex/PandaKit.app/Contents/Resources/Runtime/bin/python3 -B -m unittest discover -s Components/BambuObjectColorMatch/Tests
./Scripts/package.sh --adhoc
```

For a stable release, run `./Scripts/package.sh --adhoc-stable` and `./Scripts/publish-update.sh --adhoc-stable`, then sync the signed feed to both channels. To publish a test update, run `./Scripts/publish-update.sh --adhoc` after packaging. It signs the update using the local Keychain key. Upload the matching `*-update.zip` to the GitHub Release and sync the testing feed. Prereleases update only the testing feed. [Publishing script](https://github.com/zouxiao7777/PandaKit/blob/main/Scripts/publish-update.sh) · [Testing feed](https://github.com/zouxiao7777/PandaKit/blob/main/Updates/testing.xml)

</details>

---

PandaKit is developed by Zou Xiao and released under the MIT license. The pigment mixer retains Justin Hayes’s MIT notice. [License](https://github.com/zouxiao7777/PandaKit/blob/main/LICENSE) · [Author](https://github.com/zouxiao7777)
