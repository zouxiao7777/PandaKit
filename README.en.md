# PandaKit

[简体中文](README.md) · [macOS installation](#install-and-select-a-project) · [Report an issue](https://github.com/zouxiao7777/PandaKit/issues)

PandaKit is a color-management and project utility for Bambu Studio on macOS. Open the standalone app and choose a Studio project, or invoke a tool directly from the project you are working on in Studio. Both routes use the same running application, editor and preferences.

| Group | Command | When to use it |
| --- | --- | --- |
| Color Management | Import and Match Colors | Convert a model with materials, textures or vertex colors into a 3MF painted with your available filaments. |
| Color Management | Recolor Selected Object | Edit filament assignments on one or more objects in an existing Studio project. |
| Utilities | Print Color Check | Check the planned colors against the actual AMS slot assignments before sending a plate. |
| Utilities | AutoSave | Save named projects at a regular interval or save a particular Studio project immediately. |

![Matching the sample lighthouse to a filament palette](Docs/screenshots/match-en.png)

## Install and select a project

If you already have 0.8.44 or later, click **Check for Updates** in the lower-left corner of the workspace. Use **Source** next to it to select a download source. Automatic mode tries GitHub first, then gh-proxy.com and ghproxy.net on connection failures. PandaKit verifies the signatures on the feed and the update archive. For a first installation, download the DMG from the newest test build on [GitHub Releases](https://github.com/zouxiao7777/PandaKit/releases). These builds use ad-hoc signing and have no Apple notarization. macOS may display a developer verification warning the first time you open the installer.

1. On an Apple silicon Mac running macOS 14 or later, open the PandaKit DMG, run **PandaKit Installer**, then choose **Install PandaKit**. The installer places the app in `~/Applications/PandaKit.app` and also supports updates and removal. If macOS asks for Screen Recording or Accessibility access again after an update, open **App permissions** in the lower-left corner of the workspace. Starting with 0.8.44, **Check for Updates** in the lower-left corner checks GitHub. PandaKit also checks periodically. Enable automatic download and installation under **PandaKit → Software Updates**.
2. In **PandaKit Workspace**, use **Select a 3MF project** to pick a running project or one of the ten most recently used projects. Process IDs distinguish running projects with identical names. The **Other** group lets you choose a 3MF file or create a blank Studio project. The **circular refresh arrow** updates the list. The **Bambu Studio icon with the up-right arrow** brings a running project forward or opens the selected file. Print Color Check opens in a centered window that you can enlarge. Find **About PandaKit** in the lower-right corner of the workspace. Launching PandaKit again or invoking it from Studio uses the same PandaKit instance.
3. From an official Studio installation, click a command on the floating toolbar over the current project. Hover for details. AutoSave displays its interval or off state. Drag the panda handle to move the toolbar and use the arrow to collapse it. The PandaKit menu-bar item controls toolbar visibility and interface language. A source integration adds the same commands to the File menu of a custom Studio build. [Studio integration](Integrations/AppKit/README.md)
4. Model import and object editing require the macOS desktop build of Blender with its bundled Python. AutoSave and Print Color Check work independently. Import supports OBJ, GLB/glTF, PLY, FBX and STL, plus supported subsets of 3MF, AMF and SVG. STEP/STP requires an Open CASCADE runtime. With uv installed, run `Components/BambuObjectColorMatch/setup-step.sh` to set it up.

![The standalone workspace with the project picker and both command groups](Docs/screenshots/workspace-en.png)

If older companion apps still appear in the Studio Services menu, open macOS **System Settings → Keyboard → Keyboard Shortcuts → Services → General** and turn off their PandaKit, import, recolor and print-check entries.

![Compact English Studio toolbar](Docs/screenshots/toolbar-en.png)

Click **App permissions** in the lower-left corner of the workspace for guided Accessibility and Screen Recording setup. Hover over the button to see what each permission enables. The dialog also opens either settings pane directly. Click the globe and current language next to it to switch between Simplified Chinese and English.

## Color Management

### Import, simplify and compare

- Drop a model into the import window or select a file. For textured OBJ files, keep the MTL and referenced textures at their expected locations. To try the lighthouse in the screenshots, download both the OBJ and its companion MTL. [Harbor Light sample](Examples/Harbor-Light)
- In **Simplify Colors**, choose an automatic palette size or request 1–32 target colors. Adjust boundary smoothing and small-region handling and inspect each color’s share of the surface area. Compare the original with the target colors before proceeding to filament matching.
- The original, target print and matched filament previews each show a color count. Switch between two panes and three-way comparison. The default side-by-side workspace reserves enough space for the color list and gives the rest to the preview. Drag the divider or switch to a stacked layout. Main work windows open at the available desktop size with the normal title bar and macOS menu bar.
- Drag to rotate, use the mouse wheel to zoom, slide two fingers on a trackpad to pan, or pinch to zoom. The panes share the camera. Reset the view inside the preview and switch between 3D navigation and color picking. A tap of Command over the preview toggles the mode. Picking reveals the selection tools. Hover over the model to inspect the color name and hex value.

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

**Print Color Check.** Slice the plate, open **Send Print Job** and click **Check colors** at the top of the left preview. The standalone workspace also has an entry under **Utilities**. Project colors appear on the left and the current job’s AMS colors on the right. **3D navigation** moves both models together. The mouse wheel zooms. On a trackpad, slide two fingers to pan or pinch to zoom. In **Inspect color**, the pointer marks the same spot on each model. Click the model to identify its filament. Unassigned regions appear gray in the AMS view.

The filament cards show the project material, assigned slot and nozzle details provided by Studio. Click a card to see the printer’s available choices and their compatibility for that filament. Refresh rereads the available printer filaments. Select a slot and click **Confirm** to preview it. An unreadable slot has a warning you can click to choose manually. Tap Command over the preview to switch between navigation and color inspection. **Save** updates the open job and closes the window after verifying its assignments. **Close** discards pending changes. A neutral badge marks each selected filament whose color differs noticeably from the project color. The picker shows the remaining filament sector from each Studio reel. Sending the job remains a separate action in Studio. Reading uses macOS Screen Recording permission and changing a slot uses Accessibility. Slot changes have been tested on H3C in single-nozzle-diameter mode, and compact card reading on P1S.

![Inspecting actual AMS slot colors and the used project filaments](Docs/screenshots/print-check-en.png)

**AutoSave.** Save a new project once in Studio, then choose an interval from one minute to 30 days, entered in minutes or hours. Click **OK** to apply the new schedule immediately. **Cancel** or closing the window discards your edits. PandaKit uses Accessibility to invoke Studio’s own save command. It defers saves during text entry and while dialogs are open. The settings window includes a manual save for the targeted project. PandaKit recognizes the legacy AutoSave extension and its preferences to avoid duplicate timers for the same Studio process.

![AutoSave interval, manual save and access status](Docs/screenshots/autosave-en.png)

For update-enabled releases, run `./Scripts/publish-update.sh` after packaging (add `--adhoc` for test builds). It signs the installer's app ZIP with the PandaKit update key in the macOS keychain. Upload the versioned `*-update.zip` to its GitHub Release. After publishing, copy the generated XML into `Updates/` on the main branch. Stable releases advance both feeds. Prereleases advance only the testing feed.

## Build and test

Install Xcode Command Line Tools or Xcode on an Apple silicon Mac. Use a recent macOS SDK with the ScreenCaptureKit window picker. Development builds default to `build/Development.noindex/`. For updates, replace the installed app using the installer and keep historical releases as DMG or ZIP archives.

```sh
./build.sh
open build/Development.noindex/PandaKit.app
./Tests/test.sh
node --test Components/BambuObjectColorMatch/Tests/test_*.js
```

Engine tests use Blender’s Python and NumPy. Adjust the interpreter path for the Blender version installed on your Mac.

```sh
export PANDAKIT_ENGINE_DIR="$PWD/build/Development.noindex/PandaKit.app/Contents/Resources/Engine"
/Applications/Blender.app/Contents/Resources/5.2/python/bin/python3.13 -B -m unittest discover -s Components/BambuObjectColorMatch/Tests
./Scripts/package.sh --adhoc
```

Test packages go to `dist/adhoc/`. To optionally build an Apple-notarized package in `dist/`, set `PANDAKIT_SIGN_IDENTITY` to the full name or SHA-1 fingerprint of a Developer ID Application identity in your keychain. Store notarization credentials with `xcrun notarytool store-credentials` and set `PANDAKIT_NOTARY_PROFILE` to that profile name. Run `./Scripts/package.sh` to notarize and staple the app, installer and DMG. Packaging mounts the final image, checks Gatekeeper acceptance for the installer and its payload, and compares the Sparkle ZIP before writing to `dist/`. Use a new version and build number for the first notarized release. Users may need to grant access once when moving to the first Developer ID build. For subsequent updates, keep the same bundle identifier and developer team, and set `PANDAKIT_PREVIOUS_APP` to the previous Developer ID release’s PandaKit.app. Packaging then verifies the new app against the previous release’s designated requirement.

`Sources/` contains the application, single-instance routing, project workspace and toolbar. `Components/` contains AutoSave, the color editor and Print Color Check. `Installer/` and `Scripts/package.sh` produce a DMG, source ZIP and Studio File-menu patch. To test the installer lifecycle, pass the installer’s `PandaKit.zip`, expected version and an optional older app path to `Tests/test.sh`.

PandaKit is MIT licensed. The pigment mixer retains Justin Hayes’s MIT notice. Studio and Blender are used from their local installations. Created by Zou Xiao. [License](LICENSE) · [Author @zouxiao7777](https://github.com/zouxiao7777)
