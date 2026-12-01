# PandaKit

[简体中文](README.md) · [Download for macOS](https://github.com/zouxiao7777/PandaKit/releases/latest) · [Report an issue](https://github.com/zouxiao7777/PandaKit/issues)

PandaKit is a color-management and project utility for Bambu Studio on macOS. Open the standalone app and choose a Studio project, or invoke a tool directly from the project you are working on in Studio. Both routes use the same running application, editor and preferences.

| Group | Command | When to use it |
| --- | --- | --- |
| Color Management | Import and Match Colors | Convert a model with materials, textures or vertex colors into a 3MF painted with your available filaments. |
| Color Management | Recolor Selected Object | Edit filament assignments on one or more objects in an existing Studio project. |
| Utilities | Print Color Check | Check the planned colors against the actual AMS slot assignments before sending a plate. |
| Utilities | AutoSave | Save named projects at a regular interval or save a particular Studio project immediately. |

![Matching the sample lighthouse to a filament palette](Docs/screenshots/match-en.png)

## Install and select a project

1. On an Apple silicon Mac running macOS 14 or later, open the release DMG, run **PandaKit Installer**, then choose **Install PandaKit**. The installer places the app in `~/Applications/PandaKit.app` and also supports updates and removal. Release builds are ad-hoc signed and have not been notarized by Apple.
2. In **PandaKit Workspace**, use **Select a 3MF project** to pick a running project or one of the ten most recently used projects. Process IDs distinguish running projects with identical names. The **Other** group lets you choose a 3MF file or create a blank Studio project. **Refresh list** updates the picker. **Open in Bambu Studio** brings a running project forward or opens the selected file. The workspace and AutoSave settings open in compact windows. The color editor and Print Color Check use the available screen area. Find **About PandaKit** in the lower-right corner of the workspace. Launching PandaKit again or invoking it from Studio uses the same PandaKit instance.
3. From an official Studio installation, click a command on the floating toolbar over the current project, or use **Bambu Studio → Services → PandaKit**. Drag the panda handle to move the toolbar and use the arrow to collapse it. The PandaKit menu-bar item controls toolbar visibility and interface language. A source integration adds the same commands to the File menu of a custom Studio build. [Studio integration](Integrations/AppKit/README.md)
4. Model import and object editing require the macOS desktop build of Blender with its bundled Python. AutoSave and Print Color Check work independently. Import supports OBJ, GLB/glTF, PLY, FBX and STL, plus supported subsets of 3MF, AMF and SVG. STEP/STP requires an Open CASCADE runtime. With uv installed, run `Components/BambuObjectColorMatch/setup-step.sh` to set it up.

![The standalone workspace with the project picker and both command groups](Docs/screenshots/workspace-en.png)

![Compact English Studio toolbar](Docs/screenshots/toolbar-en.png)

## Color Management

### Import, simplify and compare

- Drop a model into the import window or select a file. For textured OBJ files, keep the MTL and referenced textures at their expected locations. To try the lighthouse in the screenshots, download both the OBJ and its companion MTL. [Harbor Light sample](Examples/Harbor-Light)
- In **Simplify Colors**, choose an automatic palette size or request 1–32 target colors. Adjust boundary smoothing and small-region handling and inspect each color’s share of the surface area. Compare the original with the target colors before proceeding to filament matching.
- The original, target print and matched filament previews each show a color count. Switch between two panes and three-way comparison. The default side-by-side workspace reserves enough space for the color list and gives the rest to the preview. Drag the divider or switch to a stacked layout. Main work windows open at the available desktop size with the normal title bar and macOS menu bar.
- Drag to rotate, scroll with two fingers to pan, and pinch to zoom. The panes share the camera. Reset the view inside the preview and switch between 3D navigation and color picking. A tap of Command over the preview toggles the mode. Picking reveals the selection tools. Hover over the model to inspect the color name and hex value.

![Original and target print colors in the simplification step](Docs/screenshots/simplify-en.png)

### Three ways to select surfaces

| Mode | Behavior |
| --- | --- |
| Global selection | Find surfaces assigned to the same target color and choose a filament for the group. Local selection can distinguish disconnected areas with the same color. |
| Local selection | Select a connected region. Adjust precision with the slider or the + / − keys. **Same color only** restricts selection at color boundaries. Switch from a single region to multiple regions even after selecting the first area. The current multi-region edit supports add, subtract, undo, redo and reset. |
| Object selection | When the file retains object identity, select whole objects in the preview or select several by name. Saving creates one **Model object: name** entry per object in a separate group. Hover over the cube icon to see an enlarged snapshot. |

A single-color local region keeps its color name. A region spanning several colors is labeled **Multiple colors @ Region N**. Hover over its palette icon for the complete list of swatches, names and hex values. When a new local region overlaps a saved one, choose to replace the overlap or keep the existing assignment. Global and local assignments can override parts of a whole object. Applying a new filament to the entire object asks for confirmation if it would replace existing surface assignments. Lock, delete, merge, undo and redo help manage the list. Saving a color object changes filament assignment while preserving the per-face colors of the target print preview.

### Filament sources and blends

Load filaments from a running Studio project, a saved 3MF, an attached printer’s reported slots or the sample palette. Registered color names appear in the list, picker and hover panels alongside slot numbers and hex values. A color-value-based name fills in when a registered name is unavailable. Device reads use Studio’s installed networking plugin and its authenticated connection. If the cloud directory is unavailable, try **Studio Current Device** to query the active printer.

The editor starts with single-filament matches. Enable mixing to compare blends of two or three compatible base filaments, use the official PLA Palette set for a supported machine, or specify your own components and percentages. The exported 3MF carries the face assignments and recipes. The spool actually loaded, surface finish and print settings also influence the physical result.

### Edit an existing object and return to Studio

Save an editable project in Studio, select one or more objects and invoke **Recolor Selected Object**. When Studio reports no selection and the project contains a single editable object, PandaKit loads it directly. In projects with multiple objects, PandaKit matches selected rows in Studio’s object tree and can read the canvas selection from the same Studio window through macOS. If the selection is unavailable or the names are ambiguous, the project object list opens for manual selection. The list works without Screen Recording access. Existing objects enter at filament matching and can return to simplification. Add a newly imported model to the chosen project, save an edited project as a copy, or write back to the original with a backup. Reopen the updated project in Studio and slice again.

## Utilities

**Print Color Check.** Select a sliced project in the PandaKit workspace and choose **Utilities → Print Color Check** to see its project colors. You can also open the check from the Studio toolbar. When **Send Print Job** is open, PandaKit reads the filament cards for that Studio project automatically. A card with a red warning icon appears as unassigned, and its regions are gray. Assign a slot in Studio to update the preview. Export becomes available when every filament has a slot. If macOS denies screen recording, use the permission settings button or import a screenshot of the entire print window. Compare the project filament number, destination slot and registered color. Switch between the project colors, AMS colors and plate image. Click a surface or swatch to highlight a filament. Export a 4K side-by-side image or an actual-colors-only view. In the example, project filament 4 is routed to yellow A1 and filament 7 to white A3.

If macOS denies automatic capture or there are multiple candidate windows, use **Select Print Window** and choose that project’s send dialog in the system picker. You can also import a complete screenshot of the dialog. The reader checks the used filaments and estimated weight against the slice. The light-mode compact P1S cards and H3C single-nozzle-diameter cards have been checked with Studio 2.9.1.70. Other layouts, hidden cards or partial screenshots may prevent identification. Return to Studio to confirm and send the job yourself.

![Inspecting actual AMS slot colors and the used project filaments](Docs/screenshots/print-check-en.png)

**AutoSave.** Save a new project once in Studio, then choose an interval from one minute to 30 days, entered in minutes or hours. PandaKit uses Accessibility to invoke Studio’s own save command. It defers saves during text entry and while dialogs are open. The settings window includes a manual save for the targeted project. PandaKit recognizes the legacy AutoSave extension and its preferences to avoid duplicate timers for the same Studio process.

![AutoSave interval, manual save and access status](Docs/screenshots/autosave-en.png)

## Build and test

Install Xcode Command Line Tools or Xcode on an Apple silicon Mac. Use a recent macOS SDK with the ScreenCaptureKit window picker. Build to a new destination.

```sh
./build.sh build/PandaKit.app
open build/PandaKit.app
./Tests/test.sh
node --test Components/BambuObjectColorMatch/Tests/test_*.js
```

Engine tests use Blender’s Python and NumPy. Adjust the interpreter path for the Blender version installed on your Mac.

```sh
export PANDAKIT_ENGINE_DIR="$PWD/build/PandaKit.app/Contents/Resources/Engine"
/Applications/Blender.app/Contents/Resources/5.2/python/bin/python3.13 -B -m unittest discover -s Components/BambuObjectColorMatch/Tests
./Scripts/package.sh
```

`Sources/` contains the application, single-instance routing, project workspace and toolbar. `Components/` contains AutoSave, the color editor and Print Color Check. `Installer/` and `Scripts/package.sh` produce a DMG, source ZIP and Studio File-menu patch under `dist/`. To test the installer lifecycle, pass the installer’s `PandaKit.zip`, expected version and an optional older app path to `Tests/test.sh`.

PandaKit is MIT licensed. The pigment mixer retains Justin Hayes’s MIT notice. Studio and Blender are used from their local installations. Created by Zou Xiao. [License](LICENSE) · [Author @zouxiao7777](https://github.com/zouxiao7777)
