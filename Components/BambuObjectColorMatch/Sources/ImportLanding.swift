import AppKit
import UniformTypeIdentifiers

/// Finder supplies real file URLs, so the importer can resolve the OBJ's MTL and textures alongside it.
private final class ModelDropZone: NSView {
  var hover: (Bool) -> Void = { _ in }
  var accept: ([URL]) -> Void = { _ in }

  override init(frame: NSRect) {
    super.init(frame: frame)
    registerForDraggedTypes([.fileURL])
  }
  required init?(coder: NSCoder) { fatalError() }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard sender.draggingSourceOperationMask.contains(.copy),
      sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    else { return [] }
    hover(true)
    return .copy
  }
  override func draggingExited(_ sender: NSDraggingInfo?) { hover(false) }
  override func draggingEnded(_ sender: NSDraggingInfo) { hover(false) }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    hover(false)
    let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                     options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    // End Finder's drag session before presenting a possible unsaved-changes alert.
    DispatchQueue.main.async { [weak self] in self?.accept(urls) }
    return true
  }
}

final class ImportLanding: NSView {
  private let zone = ModelDropZone()
  private let heading = NSTextField(labelWithString: "")
  private let formats = NSTextField(labelWithString: "OBJ · GLB · glTF · STL · 3MF · PLY · FBX · AMF · SVG · STEP")
  private let message = NSTextField(wrappingLabelWithString: "")
  private let choose = NSButton()
  private let back = NSButton()
  private let language = NSPopUpButton()
  private let projectLabel = NSTextField(labelWithString: "")
  private let icon = NSImageView()
  private let outline = CAShapeLayer()
  private let accent = NSColor(srgbRed: 0.08, green: 0.39, blue: 0.29, alpha: 1)
  private var hovering = false
  private var invalid = false
  private var english = false
  private var projectName: String?
  var select: (URL) -> Void = { _ in }
  var resume: () -> Void = {}
  var changeLanguage: (Bool) -> Void = { _ in }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    zone.wantsLayer = true
    zone.layer?.cornerRadius = 18
    outline.fillColor = nil
    outline.lineWidth = 1.5
    outline.lineDashPattern = [7, 5]
    zone.layer?.addSublayer(outline)
    zone.setAccessibilityElement(false)
    zone.hover = { [weak self] value in
      guard let self else { return }
      hovering = value
      style()
    }
    zone.accept = { [weak self] urls in self?.receive(urls) }
    icon.image = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 42, weight: .regular))
    icon.contentTintColor = accent
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.setAccessibilityElement(false)
    heading.font = .systemFont(ofSize: 25, weight: .semibold)
    heading.alignment = .center
    formats.font = .systemFont(ofSize: 12, weight: .medium)
    formats.textColor = .secondaryLabelColor
    message.alignment = .center
    message.font = .systemFont(ofSize: 13)
    message.maximumNumberOfLines = 3
    choose.bezelStyle = .rounded
    choose.controlSize = .large
    choose.bezelColor = accent
    choose.keyEquivalent = "\r"
    choose.font = .systemFont(ofSize: 14, weight: .semibold)
    choose.target = self
    choose.action = #selector(pick)
    back.bezelStyle = .rounded
    back.target = self
    back.action = #selector(goBack)
    language.addItems(withTitles: ["中文", "English"])
    language.target = self
    language.action = #selector(switchLanguage)
    projectLabel.textColor = .secondaryLabelColor
    projectLabel.lineBreakMode = .byTruncatingTail
    projectLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    let content = NSStackView(views: [icon, heading, formats, choose, message])
    content.orientation = .vertical
    content.alignment = .centerX
    content.spacing = 12
    content.setCustomSpacing(22, after: formats)
    content.setCustomSpacing(14, after: choose)
    for v in [zone, back, language, projectLabel] {
      v.translatesAutoresizingMaskIntoConstraints = false
      addSubview(v)
    }
    content.translatesAutoresizingMaskIntoConstraints = false
    zone.addSubview(content)
    let preferredWidth = zone.widthAnchor.constraint(equalToConstant: 790)
    let preferredHeight = zone.heightAnchor.constraint(equalToConstant: 336)
    preferredHeight.priority = NSLayoutConstraint.Priority(1)
    preferredWidth.priority = NSLayoutConstraint.Priority(1)
    NSLayoutConstraint.activate([
      zone.centerXAnchor.constraint(equalTo: centerXAnchor),
      zone.centerYAnchor.constraint(equalTo: centerYAnchor),
      zone.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -48), preferredWidth,
      zone.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor, constant: -100), preferredHeight,
      content.centerXAnchor.constraint(equalTo: zone.centerXAnchor),
      content.centerYAnchor.constraint(equalTo: zone.centerYAnchor),
      content.widthAnchor.constraint(equalTo: zone.widthAnchor, constant: -48),
      message.widthAnchor.constraint(equalTo: content.widthAnchor),
      icon.heightAnchor.constraint(equalToConstant: 48), icon.widthAnchor.constraint(equalToConstant: 54),
      choose.widthAnchor.constraint(greaterThanOrEqualToConstant: 136),
      language.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
      language.topAnchor.constraint(equalTo: topAnchor, constant: 18),
      projectLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
      projectLabel.trailingAnchor.constraint(lessThanOrEqualTo: language.leadingAnchor, constant: -16),
      projectLabel.centerYAnchor.constraint(equalTo: language.centerYAnchor),
      back.topAnchor.constraint(equalTo: zone.bottomAnchor, constant: 14),
      back.centerXAnchor.constraint(equalTo: centerXAnchor)
    ])
  }
  required init?(coder: NSCoder) { fatalError() }

  func configure(english: Bool, project: String?, canResume: Bool) {
    self.english = english
    projectName = project
    invalid = false
    hovering = false
    back.isHidden = !canResume
    localize()
  }
  private func localize() {
    language.selectItem(at: english ? 1 : 0)
    language.setAccessibilityLabel(english ? "Interface language" : "界面语言")
    projectLabel.stringValue = projectName.map { (english ? "Destination · " : "目标工程 · ") + $0 } ?? ""
    back.title = english ? "Return to current model" : "返回当前模型"
    choose.attributedTitle = NSAttributedString(string: english ? "Choose File…" : "选择文件…",
      attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 14, weight: .semibold)])
    message.stringValue = english ? "For OBJ, keep the MTL and textures in their original folders."
                                  : "导入 OBJ 时，请把 MTL 和贴图保留在模型引用的位置。"
    style()
  }
  private func style() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
      zone.layer?.backgroundColor = hovering ? accent.withAlphaComponent(0.12).cgColor : NSColor.controlBackgroundColor.cgColor
      outline.strokeColor = (hovering ? accent : NSColor.secondaryLabelColor.withAlphaComponent(0.5)).cgColor
      message.textColor = invalid ? .systemRed : .secondaryLabelColor
    }
    heading.stringValue = hovering ? (english ? "Release to import" : "松开以导入模型")
                                 : (english ? "Drop a model file here" : "将模型文件拖到这里")
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    style()
  }
  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    outline.frame = zone.bounds
    outline.path = CGPath(roundedRect: zone.bounds.insetBy(dx: 1, dy: 1), cornerWidth: 18, cornerHeight: 18, transform: nil)
    CATransaction.commit()
  }
  @objc private func goBack() { resume() }
  @objc private func switchLanguage() {
    english = language.indexOfSelectedItem == 1
    invalid = false
    localize()
    changeLanguage(english)
  }
  @objc private func pick() {
    guard let window, window.attachedSheet == nil else { return }
    let panel = NSOpenPanel()
    panel.title = english ? "Choose a model file" : "选择模型文件"
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = modelExtensions.compactMap { UTType(filenameExtension: $0) }
    panel.beginSheetModal(for: window) { [weak self] response in
      if response == .OK, let url = panel.url { self?.receive([url]) }
    }
  }
  private func receive(_ urls: [URL]) {
    guard !isHidden else { return }
    if urls.count != 1 {
      message.stringValue = english ? "Drop one model file at a time." : "请一次拖入一个模型文件。"
    } else if let url = urls.first, url.isFileURL, modelExtensions.contains(url.pathExtension.lowercased()),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: url.path) {
      select(url)
      return
    } else {
      message.stringValue = english ? "Choose a readable file in one of the model formats above." : "请选择上方支持格式的模型文件，并确认文件可以读取。"
    }
    invalid = true
    style()
    NSAccessibility.post(element: message, notification: .valueChanged)
  }
}
