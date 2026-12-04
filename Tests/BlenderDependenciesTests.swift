import AppKit

@main struct BlenderDependenciesTests {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at:directory) }
        let bundle = directory.appendingPathComponent("Blender.app")
        let contents = bundle.appendingPathComponent("Contents")
        let python = contents.appendingPathComponent("Resources/5.0/python/bin/python3.12")
        let binary = contents.appendingPathComponent("MacOS/Blender")
        try manager.createDirectory(at:python.deletingLastPathComponent(),withIntermediateDirectories:true)
        try manager.createDirectory(at:binary.deletingLastPathComponent(),withIntermediateDirectories:true)
        let info = ["CFBundleIdentifier":"org.blenderfoundation.blender","CFBundlePackageType":"APPL","CFBundleShortVersionString":"5.0.1","CFBundleExecutable":"Blender"]
        try PropertyListSerialization.data(fromPropertyList:info,format:.xml,options:0).write(to:contents.appendingPathComponent("Info.plist"))
        try Data().write(to:binary)
        try manager.setAttributes([.posixPermissions:0o755],ofItemAtPath:binary.path)
        precondition(BlenderRuntime(bundle:bundle) == nil)
        var attempts = 0
        var resumed = 0
        let dialog = BlenderDependencies(locate:{BlenderRuntime(bundle:bundle)}, install:{
            attempts += 1
            if attempts == 1 { throw CocoaError(.fileReadUnknown) }
            try Data().write(to:python)
            try manager.setAttributes([.posixPermissions:0o755],ofItemAtPath:python.path)
        })
        func views(_ v:NSView)->[NSView] { [v]+v.subviews.flatMap(views) }
        func until(_ predicate:() -> Bool) {
            let end = Date().addingTimeInterval(5)
            while !predicate() && Date() < end { RunLoop.main.run(until:Date().addingTimeInterval(0.02)) }
            precondition(predicate())
        }
        dialog.show(english:false,then:{resumed += 1})
        let win = NSApp.windows.first{ $0.title == "3D渲染引擎" }!
        let controls = views(win.contentView!).compactMap{ $0 as? NSButton }
        let install = controls.first{ $0.title == "下载并安装 Blender" }!
        let picker = controls.compactMap { $0 as? NSPopUpButton }.first!
        precondition(picker.itemTitles == ["内置", "Blender"])
        func choose(_ index: Int) {
            picker.selectItem(at: index)
            _ = picker.sendAction(picker.action!, to: picker.target)
        }
        precondition(install.isHidden && attempts == 0)
        choose(1)
        precondition(!install.isHidden && attempts == 0)
        controls.first{ $0.title == "关闭" }!.performClick(nil)
        precondition(resumed == 0 && attempts == 0)
        dialog.show(english:false,then:{resumed += 1})
        choose(1)
        install.performClick(nil)
        until { install.title == "重试安装 Blender" }
        precondition(resumed == 0)
        install.performClick(nil)
        until { resumed == 1 }
        precondition(!win.isVisible && attempts == 2 && BlenderRuntime(bundle:bundle)?.version == "5.0.1")
        dialog.show(english:true)
        precondition(win.title == "3D rendering engine" && picker.itemTitles == ["Built-in", "Blender"])
        precondition(picker.titleOfSelectedItem == "Blender" && install.isHidden)
        precondition(views(win.contentView!).compactMap{ $0 as? NSTextField }.contains{ $0.stringValue.contains("Blender installed · 5.0.1") })
        choose(0)
        precondition(ModelEngine.current == .builtin && install.isHidden)
        win.close()
        print("PASS Blender dependency dialog: missing Python, cancel, retry, resume, installed status")
    }
}
