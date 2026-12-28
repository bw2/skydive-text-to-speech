import CoreGraphics
import CoreML
import Vision

struct Reading {
    var text: String?
    var note: String
    var box: CGRect?
    var isCapsule = false
}

/// Find neutral rounded panels before asking Vision to recognize anything.
struct Detector {
    private let width: Int
    private let height: Int
    private var pixels: [UInt8]

    init?(image: CGImage, scale: CGFloat) {
        width = Int(CGFloat(image.width) / scale)
        height = Int(CGFloat(image.height) / scale)
        guard width >= Scope.minimumOCRWidth, height >= Scope.minimumOCRHeight,
              width * height <= 12_000_000 else { return nil }
        let w = width, h = height
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let rendered = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard rendered else { return nil }
        pixels = [UInt8](repeating: 0, count: w * h)
        for i in pixels.indices {
            let j = i * 4
            guard rgba[j + 3] >= 190 else { continue }
            let high = max(rgba[j], rgba[j+1], rgba[j+2])
            let low = min(rgba[j], rgba[j+1], rgba[j+2])
            guard high - low < 32 else { continue }
            if high < 65 { pixels[i] = 1 }
            if Int(low) * 5 > Int(rgba[j + 3]) * 4 { pixels[i] = 2 }
        }
    }

    mutating func boxes() -> [(rect: CGRect, capsule: Bool)] {
        // Bit 2 tracks visits while preserving color for the shape tests.
        var queue = [Int]()
        var result: [(rect: CGRect, capsule: Bool)] = []
        for start in pixels.indices where pixels[start] == 1 || pixels[start] == 2 {
            let color = pixels[start]
            queue.removeAll(keepingCapacity: true)
            queue.append(start)
            pixels[start] |= 4
            var left = start % width, right = left, bottom = start / width
            let top = bottom
            var cursor = 0
            while cursor < queue.count {
                let p = queue[cursor]
                cursor += 1
                let x = p % width
                left = min(left, x)
                right = max(right, x)
                bottom = max(bottom, p / width)
                if x > 0 && pixels[p-1] == color { pixels[p-1] |= 4; queue.append(p-1) }
                if x+1 < width && pixels[p+1] == color { pixels[p+1] |= 4; queue.append(p+1) }
                if p >= width && pixels[p-width] == color { pixels[p-width] |= 4; queue.append(p-width) }
                if p+width < pixels.count && pixels[p+width] == color {
                    pixels[p+width] |= 4
                    queue.append(p+width)
                }
            }
            let w = right - left + 1, h = bottom - top + 1
            guard (Scope.minimumOCRWidth...1100).contains(w), (Scope.minimumOCRHeight...680).contains(h),
                  w >= h / 2, queue.count > w * h * 58 / 100 else { continue }
            func pixel(_ x: Int, _ y: Int) -> UInt8 { pixels[y * width + x] & 3 }
            // Rounded corners must cut inward, with a solid band on each side.
            let inset = min(12, h / 4)
            let corners = [(left, top, 1, 1), (right, top, -1, 1),
                           (left, bottom, 1, -1), (right, bottom, -1, -1)]
            guard corners.allSatisfy({ x, y, dx, dy in
                pixel(x + dx, y + dy) != color &&
                pixel(x + dx * inset, y + dy * inset) == color
            }) else { continue }
            // A compact capsule is usually a status control even with unfamiliar text.
            // At small heights a deeper sample point would also match rounded rectangles.
            let capInset = h < 34 ? (h - 1) / 4 : h / 5
            let capsule = w < 270 && h < 62 && corners.allSatisfy({ x, y, dx, dy in
                pixel(x + dx * capInset, y + dy) != color
            })
            // Only a plausible text capsule can be narrower than a regular panel.
            if capsule {
                guard (34...52).contains(h), w >= h + 6 else { continue }
            } else if w < 84 { continue }
            var ink = 0
            for y in (top+4)..<(bottom-3) {
                for x in (left+4)..<(right-3) where pixel(x, y) == 3 - color { ink += 1 }
            }
            guard ink >= max(18, w * h / 400), ink < w * h / 3 else { continue }
            result.append((CGRect(x: left, y: top, width: w, height: h), capsule))
        }
        return result.sorted {
            if $0.capsule != $1.capsule { return !$0.capsule }
            return $0.rect.width * $0.rect.height > $1.rect.width * $1.rect.height
        }
    }

    // Give small labels enough pixels for Vision without resizing a full window.
    private static func enlarged(_ image: CGImage) -> CGImage {
        let w = 2 * image.width, h = 2 * image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    private static func textRequest() throws -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = true
        // In the windowed app, Vision's default device can stall compiling
        // the text model for the Neural Engine before returning frame one.
        for (stage, devices) in try request.supportedComputeStageDevices {
            for device in devices {
                guard case .cpu = device else { continue }
                request.setComputeDevice(device, for: stage)
            }
        }
        return request
    }

    /// macOS spends up to a minute preparing text recognition the first time an app uses it.
    /// Do that with a blank picture right after launch, so that the first reply isn't missed.
    static func prepareTextRecognition() throws {
        guard let blank = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage() else { return }
        try VNImageRequestHandler(cgImage: blank).perform([textRequest()])
    }

    static func scan(_ image: CGImage, scale: CGFloat) throws -> Reading {
        var detector = Detector(image: image, scale: scale)
        let boxes = detector?.boxes() ?? []
        var reading = Reading(note: "No rounded black or white panel")
        for (rect, capsule) in boxes.prefix(4) {
            try Task.checkCancellation()
            let box = rect.applying(CGAffineTransform(scaleX: scale, y: scale))
            guard let crop = image.cropping(to: box) else { continue }
            let request = try textRequest()
            let input = rect.height < 34 && scale < 1.5 ? enlarged(crop) : crop
            try VNImageRequestHandler(cgImage: input).perform([request])
            try Task.checkCancellation()
            let observations = (request.results ?? []).sorted {
                $0.boundingBox.midY > $1.boundingBox.midY
            }
            if capsule {
                if observations.count == 1, let text = capsuleText(observations[0], width: rect.width) {
                    return Reading(text: text, note: "Vision · Short capsule", box: box, isCapsule: true)
                }
                reading = Reading(note: "Ignored short capsule", box: box)
                continue
            }
            let lines = observations.compactMap { $0.topCandidates(1).first }
                .filter { $0.confidence >= 0.45 }.map(\.string)
            if lines.count == observations.count, let text = Reply.accept(lines.joined(separator: " ")),
               rect.height >= 34 || (lines.count == 1 && compactReply(text)) {
                return Reading(text: text, note: "Vision · \(lines.count) line(s)", box: box)
            }
            let uncertain = lines.isEmpty || lines.count != observations.count
            reading = Reading(note: uncertain ? "No confident text" : "Ignored status or label", box: box)
        }
        return reading
    }

    // Confidence describes legibility. A centered sentence can still be a status.
    private static func capsuleText(_ observation: VNRecognizedTextObservation, width: CGFloat) -> String? {
        let box = observation.boundingBox
        // Shorter phrases have approximately the same padding in points, not
        // the same fraction of the panel. Avoid icon-plus-label arrangements.
        let left = box.minX * width, right = (1 - box.maxX) * width
        guard (9...23).contains(left), (9...23).contains(right), abs(left - right) <= 8,
              abs(box.midY - 0.5) <= 0.10, (0.30...0.62).contains(box.height),
              let line = observation.topCandidates(1).first, line.confidence >= 0.95 else { return nil }
        return Reply.accept(line.string, capsule: true)
    }

    // Compact control hints and buttons can look like a single line of prose.
    private static func compactReply(_ text: String) -> Bool {
        let words = Reply.key(text)
        guard words.count >= 3, !Reply.controlFirstWords.contains(words[0]) else { return false }
        return words.count >= 5 || text.last.map { ".!?".contains($0) } == true
    }
}
