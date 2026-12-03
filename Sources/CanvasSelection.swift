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

    private static func capture(pid: pid_t, windowID: CGWindowID, region: (CGSize) -> CGRect?) async -> (CGImage, CGRect)? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let window = content.windows.first(where: {
                $0.windowID == windowID && $0.owningApplication?.processID == pid
            }) else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let size = filter.contentRect.size
            guard let rect = region(size), !rect.isEmpty, CGRect(origin: .zero, size: size).contains(rect) else { return nil }
            let config = SCStreamConfiguration()
            config.ignoreShadowsSingleWindow = true
            config.showsCursor = false
            config.sourceRect = rect
            config.width = Int(rect.width * CGFloat(filter.pointPixelScale))
            config.height = Int(rect.height * CGFloat(filter.pointPixelScale))
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return (image, rect)
        } catch { return nil }
    }

    static func read(pid: pid_t, windowID: CGWindowID) async -> Set<String> {
        let captured = await capture(pid: pid, windowID: windowID) { size in
            let width = min(475, size.width), height = min(690, size.height)
            return CGRect(x: size.width - width, y: size.height - height, width: width, height: height)
        }
        return captured.map { objectNames(in: $0.0) } ?? []
    }

    static func readNameCells(_ cells: [CGRect?], pid: pid_t, windowID: CGWindowID) async -> [Set<String>] {
        let bounds = cells.compactMap { $0 }.reduce(CGRect.null) { $0.union($1) }
        guard !bounds.isNull, let (image, region) = await capture(pid: pid, windowID: windowID, region: { _ in bounds }) else {
            return Array(repeating: [], count: cells.count)
        }
        let scale = CGFloat(image.width) / region.width
        return cells.map { cell in
            guard let cell, let crop = image.cropping(to: cell.offsetBy(dx: -region.minX, dy: -region.minY)
                .applying(CGAffineTransform(scaleX: scale, y: scale))) else { return [] }
            var names = Set<String>()
            for languages in [["zh-Hans", "en-US"], ["en-US"]] {
                let request = VNRecognizeTextRequest()
                request.usesLanguageCorrection = false
                request.recognitionLanguages = languages
                guard (try? VNImageRequestHandler(cgImage: crop).perform([request])) != nil else { continue }
                // Each crop contains one name, sometimes split by Vision at punctuation or mixed scripts.
                let words = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                    .compactMap { $0.topCandidates(1).first?.string }
                if !words.isEmpty { names.insert(words.joined(separator: " ")) }
            }
            return names
        }
    }
}
