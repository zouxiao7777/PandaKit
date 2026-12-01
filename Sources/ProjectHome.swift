import AppKit
import UniformTypeIdentifiers

final class ProjectHome: NSObject {
    private(set) var window: NSWindow?
    private let picker = NSPopUpButton()
    private let heading = NSTextField(labelWithString: "PandaKit")
    private let label = NSTextField(labelWithString: "")
    private let openButton = NSButton()
    private let reloadButton = NSButton()
    private let aboutButton = NSButton()
    private let actions = NSStackView()
    private var groupLabels = [NSTextField]()
    private var toolButtons = [NSButton]()
    private var projects = [StudioProject]()
    private var selection: String?
    private var opening = false
    private(set) var english = false
    var showAbout: (() -> Void)?
    var invoke: ((Tool, StudioProject?) -> Void)?

    private func t(_ zh: String, _ en: String) -> String { english ? en : zh }

    func show(english: Bool, preferred: pid_t?) {
        self.english = english
        if window == nil { build() }
        updateLanguage(english)
        refresh(preferred: preferred)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 372),
                         styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.collectionBehavior.insert(.fullScreenNone)
        let backdrop = HomeBackdrop(frame: w.contentView!.bounds)
        w.contentView = backdrop
        w.title = "PandaKit"
        heading.font = .systemFont(ofSize: 26, weight: .semibold)
        let mark = NSImageView()
        mark.image = pandaKitMark(side: 42)
        let brand = NSStackView(views: [mark, heading])
        brand.spacing = 12
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        picker.target = self
        picker.action = #selector(selected)
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        picker.lineBreakMode = .byTruncatingMiddle
        reloadButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        reloadButton.target = self
        reloadButton.action = #selector(reload)
        openButton.target = self
        openButton.action = #selector(openFile)
        let row = NSStackView(views: [picker, reloadButton, openButton])
        actions.orientation = .vertical
        actions.alignment = .leading
        actions.spacing = 14
        for group in Tool.Group.allCases {
            let groupLabel = NSTextField(labelWithString: "")
            groupLabel.font = .systemFont(ofSize: 13, weight: .semibold)
            groupLabels.append(groupLabel)
            let buttons = NSStackView()
            for tool in group.tools {
                let button = NSButton(title: "", target: self, action: #selector(choose(_:)))
                button.identifier = .init(tool.rawValue)
                button.image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: nil)
                button.imagePosition = .imageLeading
                buttons.addArrangedSubview(button)
                toolButtons.append(button)
            }
            let block = NSStackView(views: [groupLabel, buttons])
            block.orientation = .vertical
            block.alignment = .leading
            block.spacing = 5
            actions.addArrangedSubview(block)
        }
        let section = NSStackView(views: [label, row, actions])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 7
        section.setCustomSpacing(18, after: row)
        aboutButton.isBordered = false
        aboutButton.font = .systemFont(ofSize: 12, weight: .medium)
        aboutButton.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        aboutButton.imagePosition = .imageLeading
        aboutButton.contentTintColor = .secondaryLabelColor
        aboutButton.target = self
        aboutButton.action = #selector(openAbout)
        for view: NSView in [brand, section, aboutButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            backdrop.addSubview(view)
        }
        NSLayoutConstraint.activate([
            brand.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 30),
            brand.centerYAnchor.constraint(equalTo: backdrop.topAnchor, constant: HomeBackdrop.headerHeight / 2),
            section.leadingAnchor.constraint(equalTo: brand.leadingAnchor),
            section.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -30),
            section.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: HomeBackdrop.headerHeight + 20),
            row.widthAnchor.constraint(equalTo: section.widthAnchor),
            aboutButton.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -18),
            aboutButton.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -12)
        ])
        window = w
        w.center()
    }

    @objc private func openAbout() { showAbout?() }

    func updateLanguage(_ value: Bool) {
        english = value
        label.stringValue = t("选择正在运行的BambuStudio工程", "Select a running Bambu Studio project")
        aboutButton.title = t("关于 PandaKit", "About PandaKit")
        picker.setAccessibilityLabel(label.stringValue)
        reloadButton.toolTip = t("刷新工程列表", "Refresh projects")
        reloadButton.setAccessibilityLabel(reloadButton.toolTip!)
        openButton.title = t("打开 3MF 工程…", "Open 3MF Project…")
        for (label, group) in zip(groupLabels, Tool.Group.allCases) { label.stringValue = group.title(english: english) }
        for (button, tool) in zip(toolButtons, Tool.Group.allCases.flatMap(\.tools)) {
            button.title = tool.title(english: english).replacingOccurrences(of:"…",with:"")
        }
    }

    @objc private func selected() { selection = picker.selectedItem?.representedObject as? String }
    @objc private func reload() { refresh(preferred: nil) }

    func refresh(preferred: pid_t?) {
        guard window != nil, !opening else { return }
        projects = StudioProject.running(lastActive: preferred, all: true, forImport: true)
        picker.removeAllItems()
        for project in projects {
            let title = project.origin == nil ? t("未命名", "Untitled") : project.title
            let item = NSMenuItem(title: title + " · " + String(project.pid), action:nil,keyEquivalent:"")
            item.representedObject = project.identity
            item.toolTip = project.origin?.path
            picker.menu?.addItem(item)
        }
        if selection == nil { selection = projects.first?.identity }
        if let i = projects.firstIndex(where: { $0.identity == selection }) {
            picker.selectItem(at: i)
        } else {
            picker.insertItem(withTitle: projects.isEmpty ? t("没有运行中的工程", "No open Studio projects") : t("请选择工程", "Choose a project"),at:0)
            picker.selectItem(at:0)
        }
    }

    func bind(studio: pid_t, identity: String?) {
        let matches = StudioProject.running(lastActive: studio, all: true, forImport: true).filter { $0.pid == studio }
        selection = matches.first(where: { $0.identity == identity })?.identity
            ?? matches.first(where: { $0.identity == selection })?.identity ?? matches.first?.identity
        refresh(preferred: studio)
    }

    func withProject(_ perform: (StudioProject?) -> Void) {
        guard !opening else { window?.makeKeyAndOrderFront(nil); return }
        if let selection {
            guard let p = StudioProject.running(lastActive:nil,all:true,forImport:true).first(where: { $0.identity == selection }) else {
                show(english:english,preferred:nil)
                return
            }
            perform(p)
        } else { perform(nil) }
    }
    @objc private func choose(_ sender:NSButton) {
        guard let id=sender.identifier?.rawValue,let tool=Tool(rawValue:id) else { return }
        withProject { invoke?(tool,$0) }
    }
    @objc func openFile() {
        guard let window, !opening else { return }
        let panel=NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"3mf")!]
        panel.beginSheetModal(for:window) { [weak self] result in
            if result == .OK, let u=panel.url { self?.openProject(u) }
        }
    }
    func openProject(_ url: URL) {
        guard !opening else { return }
        let match = { (p:StudioProject) in p.origin?.resolvingSymlinksInPath().standardizedFileURL == url.resolvingSymlinksInPath().standardizedFileURL }
        if let project = StudioProject.running(lastActive:nil,all:true,forImport:true).first(where:match) {
            selection=project.identity;refresh(preferred:project.pid);return
        }
        guard let studio=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.bambulab.bambu-studio") else {
            NSApp.presentError(Failure(t("没有找到 Bambu Studio。","Bambu Studio could not be found.")));return
        }
        opening=true;picker.removeAllItems();picker.addItem(withTitle:t("正在打开 ","Opening ") + url.lastPathComponent)
        picker.isEnabled=false;openButton.isEnabled=false
        let config=NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance=true
        NSWorkspace.shared.open([url],withApplicationAt:studio,configuration:config) { app,error in
            Task { @MainActor in
                defer { self.opening=false;self.picker.isEnabled=true;self.openButton.isEnabled=true;self.refresh(preferred:app?.processIdentifier) }
                if let error { NSApp.presentError(error);return }
                guard let app else { return }
                for _ in 0..<120 {
                    if let project=StudioProject.running(lastActive:app.processIdentifier,all:true,forImport:true).first(where:{ $0.pid==app.processIdentifier && match($0) }) {
                        self.selection=project.identity;self.window?.makeKeyAndOrderFront(nil);NSApp.activate();return
                    }
                    if app.isTerminated { break }
                    try? await Task.sleep(nanoseconds:500_000_000)
                }
                NSApp.presentError(Failure(self.t("Studio 尚未报告这个工程。待工程载入后刷新列表。","Studio has not reported this project yet. Refresh after the project loads.")))
            }
        }
    }
}
