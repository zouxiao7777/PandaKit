# PandaKit

[简体中文](README.md) · [Installation and updates](#install) · [Bambu Studio Services menu](#studio-services) · [Download the macOS release](https://github.com/zouxiao7777/PandaKit/releases/latest) · [Report an issue](https://github.com/zouxiao7777/PandaKit/issues) · [Windows x64 installer](https://github.com/zouxiao7777/PandaKit/releases/download/windows-v0.8.51/PandaKit-0.8.51-Windows-x64-Setup.exe)

The Windows edition uses the 0.8.51 color workspace and supports model coloring, 3MF object editing, print color checks and Studio project AutoSave. [Windows installation and usage](https://github.com/zouxiao7777/PandaKit/blob/windows-v0.8.51/Windows/README.md)

> 🐼 “Ever since I was little, I’ve wanted to have my photo taken in color.”

Bambu Lab’s H3C and P3C tool changers make it much easier to print a model in several colors in one piece. I expect we’ll see more models like the panda holding a slice of watermelon below.

When I used Bambu Studio on my Mac, I wanted to click the red part of the watermelon and see which spool it would use. I couldn’t pick a color that way in the model preview, and even rotating a detailed mesh could be choppy. That’s why I built PandaKit. I can click a color on the model, try another spool, and see the difference right away.

Follow the watermelon flesh from left to right. It’s bright red in the original texture, stays red after simplification to eight colors, and turns pink when matched to the closest single filament I have.

![The same panda in three linked views, showing the original texture, eight target colors, and five single filaments used by the suggested mapping](Docs/screenshots/panda/overview-en.webp)

<a id="studio-services"></a>
## Open PandaKit from Bambu Studio’s Services menu

After [installing PandaKit 0.8.48 or later](#install), click the project window you want to work on in the official macOS version of Bambu Studio. In the **menu bar at the top of the screen**, open **Bambu Studio → Services** and click one of the four commands below. **PandaKit Color Management** and **PandaKit Utilities** are prefixes in the command names.

| Full name in the Services menu | What it does |
| --- | --- |
| PandaKit Color Management · Import and Match Colors | [Import a model and simplify its colors](#import), then [match them to your filaments](#match) |
| PandaKit Color Management · Recolor Selected Object | [Change the colors of a selected object in a saved project](#edit) |
| PandaKit Utilities · Print Color Check | [See which AMS slot will print each part of a sliced plate](#check) |
| PandaKit Utilities · AutoSave | [Save the project now or set a save interval](#autosave) |

![The Services menu in official Bambu Studio 2.9.1.70, shown in Simplified Chinese. Each of the four PandaKit commands occupies its own row.](Docs/screenshots/services-menu-zh.png)

All four commands were tested individually in the official Bambu Studio 2.9.1.70 release. Choosing a command launches PandaKit if it’s closed. To switch projects, click the other project window before choosing the command again. To assign a shortcut, look for the full command name in **System Settings → Keyboard → Keyboard Shortcuts → Services**.

In the color editor, you can also [change just the flesh, rind, or a whole object](#select), or [mix a color from your spools and export a 3MF](#mix).

<a id="install-and-select-a-project"></a>
<a id="install"></a>
## Install, update, and choose a project

1. On an **Apple silicon Mac running macOS 14 or later**, download and open the DMG. Launch **PandaKit Installer** and choose **Install PandaKit**. The installer puts the app in `~/Applications/PandaKit.app` and can also update or uninstall it. [Download PandaKit-0.8.48-macOS-arm64.dmg](https://github.com/zouxiao7777/PandaKit/releases/download/v0.8.48/PandaKit-0.8.48-macOS-arm64.dmg) · [v0.8.48 release notes](https://github.com/zouxiao7777/PandaKit/releases/tag/v0.8.48)
2. This release uses ad-hoc signing and has no Apple notarization. macOS may display a developer verification warning on first launch. Accessibility lets PandaKit invoke Studio’s save command and change slot selections. Screen Recording lets it read filament cards and identify selections on the Studio canvas. Open **App permissions** in the workspace to see the two statuses separately. A red **Needs access** marks a permission to enable in macOS System Settings. Once both are enabled, the workspace button reads **Permissions granted**. macOS may ask again after an update.
3. **Version 0.8.44 and later** can **Check for Updates** from the lower-left corner of the workspace. Automatic download and installation are available under **Software Updates** in the app menu. **Starting with 0.8.45**, the adjacent **Source** control tries GitHub first in automatic mode, then `gh-proxy.com` and `ghproxy.net` on connection failures. You can also select a source manually. Sparkle verifies the signatures on the feed and update archive. [Stable feed](Updates/stable.xml)
4. In **PandaKit Workspace**, pick a running Studio project, one of the ten recent projects, or a 3MF on disk. You can also start a blank project. The circular arrow refreshes the list. The Studio icon opens the file or brings its window forward. Use the globe to switch between Simplified Chinese and English. Process IDs distinguish running projects with the same name. Opening a tool from Studio or the workspace reuses the same PandaKit instance.

![The workspace with the watermelon panda project selected and controls for language, updates, and download source](Docs/screenshots/panda/workspace-en.webp)

The floating toolbar also opens the color tools and AutoSave. Drag the panda handle to move it, use the arrow to collapse it, and toggle its visibility from the PandaKit menu-bar item. In Studio’s send dialog, a separate **Check colors** button appears above the plate thumbnail. A custom Studio build can add these commands to the File menu. [Studio menu integration](Integrations/AppKit/README.md)

![Studio toolbar showing the two color commands and a five-minute AutoSave interval](Docs/screenshots/panda/toolbar-en.webp)

<a id="import"></a>
## Import a textured OBJ

1. Install the macOS desktop build of Blender with its bundled Python. Open **Import and Match Colors**, then drop an OBJ into the window or choose a file. For this example, the OBJ (`吃西瓜的熊猫-原模型.obj`), its referenced `.mtl`, and the base-color image (`熊猫3d模型_basecolor.jpg`) are in the same folder. For other models, preserve the relative texture paths used in the MTL.
2. PandaKit read **1,972,557 triangles and 52,998 face colors** from this OBJ. Under **Simplify colors**, enter **8** and click **Apply simplification**. Check whether the eye patches, seeds, and rind stripes are still distinct. Use **Auto count** or choose 1–32 target colors. **Advanced** lets you adjust boundary smoothing and the area threshold for merging small patches.
3. Drag to orbit and use the mouse wheel to zoom. On a trackpad, slide two fingers to pan or pinch to zoom. The panes share a camera. Switch between two and three views, choose a stacked or side-by-side layout, or drag the divider. Tap ⌘ over the preview to switch between navigation and picking.

![Original texture alongside the eight-color target, with dark eye patches, seeds, red flesh, and two greens still visible](Docs/screenshots/panda/simplify-en.webp)

To try the import steps with a model included in the repository, download the Harbor Light OBJ and its MTL into the same folder. [Sample OBJ](Examples/Harbor-Light/Harbor-Light.obj) · [Companion MTL](Examples/Harbor-Light/Harbor-Light.mtl)

The importer also reads GLB/glTF, PLY, FBX, STL, and supported subsets of 3MF, AMF, and SVG. Available colors depend on the file’s materials, textures, or vertex colors. STEP/STP requires Open CASCADE. Run the setup script from a source checkout with uv installed. AutoSave and Print Color Check work independently of Blender. [STEP runtime setup](Components/BambuObjectColorMatch/setup-step.sh)

<a id="match"></a>
## Match colors to the project’s filaments

Click **Next · Match filaments**, then **Filament source → Load filaments from 3MF** and select `吃西瓜的熊猫-PandaKit演示.3mf`. This H3C project contains **12 filament entries**, including an existing blend. PandaKit starts with single filaments. Here, the eight targets matched to **five distinct single filaments**. The red flesh (`#F21A13`) covers 7.0% of the surface and maps to **filament 4, pink PLA Basic** (`#F55A74`). Choose another filament from that row to see its effect on the model.

![The eight target colors alongside their filament preview, with surface coverage, filament numbers, names, and hex values in the table](Docs/screenshots/panda/match-en.webp)

Other sources include a running project, a connected printer, and the built-in P1S PLA sample palette. Reading printer filaments uses Studio’s network plugin, an active Studio sign-in, and an online printer. If the device directory is unavailable, try **Current Studio printer**. Numbers in a 3MF identify project filaments. Print Color Check reads the actual AMS slots selected for a send task.

<a id="select"></a>
## Select just the surface you want

Click **Pick color** at the lower left of the matching preview. All three selections below use the same OBJ.

| Mode | How to use it | Result on the panda |
| --- | --- | --- |
| **Global selection** | Click the red flesh in the target preview to locate its row. | All **119,102 triangles** assigned to that red light up. [Global selection screenshot](Docs/screenshots/panda/global-en.webp) |
| **Local selection** | Leave **Same color only** on, click one connected patch of flesh, adjust precision with the slider or + / −, and choose **Save color object**. | This pick captured **100,770 faces**. It became a ninth row with its own assignment, while the eight target colors remained available for comparison. [Saved region screenshot](Docs/screenshots/panda/region-en.webp) |
| **Object selection** | Click the object or use **Choose by name**, then save the selection. Files with several named objects support multi-select. | This OBJ contains one named mesh, so the panda and watermelon are selected together. Each selected object gets its own row. Hover over its cube icon for a snapshot. [Object selection screenshot](Docs/screenshots/panda/objects-en.webp) |

![A local patch of watermelon flesh selected, with controls for same-color boundaries, precision, multi-region selection and saving](Docs/screenshots/panda/local-en.webp)

Multi-region selection supports add, subtract, undo, redo, and reset. When regions overlap, you can keep the old assignment or overwrite the shared area. Rows can be locked, deleted, or merged, and object operations can be undone. PandaKit asks for confirmation before a whole-object assignment replaces existing surface paint.

<a id="mix"></a>
## Mix a color and export an editable 3MF

Turn on **Enable color mixing**, select the red flesh, and open **Edit recipe**. One recipe returned for this project was **45% yellow (filament 5), 15% white (8), and 40% magenta (10)**. The displayed swatch is coral, `#D76E4C`. Select two or three compatible bases, adjust their percentages, and click **Create and assign**. **Use official mixing kit** loads the PLA Palette bases for the printer model. Spool material, finish, and print settings also affect the physical result.

![Three base filaments and their percentages in the recipe editor alongside the resulting coral swatch](Docs/screenshots/panda/mix-en.webp)

OBJ coordinates have no inherent length unit. Check **Model height** at the bottom, enter **100 mm** as in this example, and choose **Save 3MF as**. Reopening the export restored the eight target colors, the separately saved flesh region, and the blend assignments. **Add to current project** hands a new object to the selected Studio project. When the blend needs its own project, the action changes to **Save and open mixed project**.

<a id="edit"></a>
## Edit a painted Studio project

1. Save an editable 3MF in Studio, select an object, and choose **Recolor Selected Object**. PandaKit can open a single editable object directly. With several objects it uses the Studio selection, or offers a list if it cannot identify the selection. Choosing by name works without Screen Recording access.
2. Open the panda’s demo 3MF. The editor starts at filament matching with the saved assembly (`组合体`) and its existing surface paint. You can also return to simplification. In this example we changed the surfaces assigned to **filament 4, pink**, to **filament 6, red PLA Sparkle**. The preview isolates the small pink area by the panda’s mouth. [See the edited area](Docs/screenshots/panda/edited-en.webp)
3. Choose **Save project copy** to keep both versions. To update the source, save any pending Studio edits first, then choose **Save to project**. PandaKit keeps a backup alongside the source on write-back. Reopen the updated file in Studio and slice again. Reopening the copy in this example confirmed that the edited row now uses filament 6.

![Reopened Studio assembly in the object editor, with its saved surface paint and existing project filament assignments](Docs/screenshots/panda/existing-en.webp)

<a id="check"></a>
## Check AMS assignments before sending

1. In Studio, choose **Slice plate**, then **Print plate**. With the required permissions enabled, **Check colors** appears above the model thumbnail the first time the send dialog opens. Click it, or open **Print Color Check** from the PandaKit workspace. The left pane draws the exterior toolpaths in project colors. After reading the send dialog, the right pane uses the slot colors selected for that task.
2. In Bambu Studio 2.9.1.70, the send dialog for plate 1 of the panda project estimated **9 h 59 min**. PandaKit read **618 layers and a height of 123.60 mm** from the matching slice and **eight filament cards** from the dialog. Look at the rind and ears below. Green project filament 3 maps to **slot 3**, registered as orange. Black project filament 7 maps to **slot 6**, registered as dark blue. The right pane shows those registered colors.
3. Leave the send dialog open and click **Read filaments**. In either **3D navigation** or **Inspect color**, move the pointer over the watermelon flesh in the left pane. The system arrow stays on the left and a dot marks the same spot on the right. Move to the right pane and they swap sides. The dot disappears over the controls or outside the preview. In **Inspect color**, click the model to identify its project filament and AMS slot.
4. Click a filament card to isolate its surfaces in both panes. Click **All colors** to restore the full model. A blue badge flags a color difference. Hover for the filament name, color code, and remaining level. If you open a slice on its own, the right pane waits for slot data. [Offline slice of the same project](Docs/screenshots/panda/slice-en.webp)

![The v0.8.47 preview shows a dot in the right pane at the pointer’s position in the left pane, with the project filament and its assigned slot below](Docs/screenshots/panda/pointer-en.webp)

This v0.8.47 preview uses the same sliced plate and its saved send-dialog screenshot. With the pointer over the flesh, the footer reads **Filament 6 → Slot 4** and shows the project’s dark red beside the slot’s pink. This example verifies the slot colors. Writing a change requires a live Studio send dialog. [Original live color check](Docs/screenshots/panda/print-check-en.webp)

**Changing a slot.** Click the pencil below the filament card to see the available slots, spool levels, and nozzle information from Studio. Disabled choices are gray. **Refresh** reads the candidates again. Select a slot and confirm to preview the change. **Save** writes the mapping back to the current send dialog. **Close** discards pending changes. If PandaKit reports that the job or slot has changed, return to the matching plate’s send dialog and read the filaments again.

<a id="autosave"></a>
## Set an AutoSave interval

Save a new Studio project manually once. Open **AutoSave** for the panda project, check **Enable timed project saving**, enter **5 minutes**, and click **OK**. Reopening the panel shows the saved interval, and the toolbar reads “every 5 min.” Intervals range from 1 minute to 30 days, entered in minutes or hours. **Save project now** invokes Studio’s save command for the target project. Scheduled saves wait while a dialog is open or you are entering text. **Cancel** or closing the panel discards pending changes to the settings.

![AutoSave enabled at five-minute intervals, with the manual save action available](Docs/screenshots/panda/autosave-en.webp)

<a id="build"></a>
## Build from source

On an Apple silicon Mac, install Xcode or the Command Line Tools with a recent macOS SDK supporting ScreenCaptureKit. Run these commands from the repository root.

```sh
./build.sh
open build/Development.noindex/PandaKit.app
./Tests/test.sh
node --test Components/BambuObjectColorMatch/Tests/test_*.js
```

The color-engine tests use Blender’s bundled Python and NumPy. Adjust the Python path for your Blender version. Ad-hoc packages are written to `dist/adhoc/`.

```sh
export PANDAKIT_ENGINE_DIR="$PWD/build/Development.noindex/PandaKit.app/Contents/Resources/Engine"
/Applications/Blender.app/Contents/Resources/5.2/python/bin/python3.13 -B -m unittest discover -s Components/BambuObjectColorMatch/Tests
./Scripts/package.sh --adhoc
```

For a stable release, run `./Scripts/package.sh --adhoc-stable` and `./Scripts/publish-update.sh --adhoc-stable`, then sync the signed feed to both channels. To publish a test update, run `./Scripts/publish-update.sh --adhoc` after packaging. It signs the update using the local Keychain key. Upload the matching `*-update.zip` to the GitHub Release and sync the testing feed. Prereleases update only the testing feed. [Publishing script](Scripts/publish-update.sh) · [Testing feed](Updates/testing.xml)

PandaKit is developed by Zou Xiao and released under the MIT license. The pigment mixer retains Justin Hayes’s MIT notice. [License](LICENSE) · [Author](https://github.com/zouxiao7777)
