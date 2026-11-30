import AppKit
import ScreenCaptureKit
import Vision

/// Studio draws its selected-object card in the canvas. Read the labelled name
/// only when the card also contains the following Size field.
enum CanvasSelection {
    static func objectNames(in image: CGImage) -> Set<String> {
        func recognize(_ languages: [String]) -> [(CGRect, String)] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = languages
            guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return [] }
            return (request.results ?? []).compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return (observation.boundingBox, candidate.string)
            }.sorted { $0.0.midY > $1.0.midY }
        }
        let lines = recognize(["zh-Hans", "en-US"])
        let namePrefix = #"^\s*(?:对象\s*(?:名字|名称)|物件名稱|對象名稱|Object\s+name)\s*[：:]\s*"#
        let sizePrefix = #"^\s*(?:大小|尺寸|Size)\s*[：:]"#
        var candidates = [Set<String>]()
        for (i, line) in lines.enumerated() {
            guard let prefix = line.1.range(of: namePrefix, options: [.regularExpression, .caseInsensitive]) else { continue }
            var name = String(line.1[prefix.upperBound...])
            var previous = line.0
            var wrapped = false
            for (box, value) in lines.dropFirst(i + 1) {
                guard abs(box.minX - line.0.minX) < 0.045 else { continue }
                guard previous.midY - box.midY < max(previous.height, box.height) * 2.6 else { break }
                if value.range(of: sizePrefix, options: [.regularExpression, .caseInsensitive]) != nil {
                    guard !name.isEmpty else { break }
                    var alternatives: Set<String> = [name]
                    // A Latin filename in a Chinese UI can be misread by the Chinese recognizer.
                    // Use a second reading only of that same already-identified label line.
                    if !wrapped {
                        let latin = recognize(["en-US"]).filter {
                            abs($0.0.midY - line.0.midY) < line.0.height * 0.45 &&
                                abs($0.0.minX - line.0.minX) < 0.035
                        }
                        if latin.count == 1, let colon = latin[0].1.firstIndex(where: { $0 == ":" || $0 == "：" }) {
                            alternatives.insert(String(latin[0].1[latin[0].1.index(after: colon)...]))
                        }
                    }
                    candidates.append(alternatives)
                    break
                }
                wrapped = true
                name += value
                previous = box
            }
        }
        return candidates.count == 1 ? candidates[0] : []
    }

    static func read(pid: pid_t, windowID: CGWindowID) async -> Set<String> {
        // Only a deliberate Recolor action reaches this permission request.
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { return [] }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let window = content.windows.first(where: {
                $0.windowID == windowID && $0.owningApplication?.processID == pid
            }) else { return [] }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.ignoreShadowsSingleWindow = true
            config.showsCursor = false
            let bounds = filter.contentRect.size
            let width = min(475, bounds.width), height = min(690, bounds.height)
            config.sourceRect = CGRect(x: bounds.width - width, y: bounds.height - height, width: width, height: height)
            config.width = Int(width * CGFloat(filter.pointPixelScale))
            config.height = Int(height * CGFloat(filter.pointPixelScale))
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return objectNames(in: image)
        } catch { return [] }
    }
}
