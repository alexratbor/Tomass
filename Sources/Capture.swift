import AppKit
import CoreML
import CoreText
import ScreenCaptureKit
@preconcurrency import Vision

// MARK: - Геометрия: AppKit (origin — левый нижний угол основного экрана) → Core Graphics (origin — левый верхний)

func cgRect(fromAppKitRect rect: CGRect) -> CGRect {
    let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 0
    return CGRect(x: rect.minX, y: primaryMaxY - rect.maxY, width: rect.width, height: rect.height)
}

// MARK: - Оверлей выделения

enum CaptureMode: Equatable {
    case copy
    case keepLineBreaks
    case translate
}

final class SnipWindow: NSWindow {
    override var canBecomeKey: Bool { true }

    init(screen: NSScreen, view: SnipOverlayView) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        self.level = .screenSaver
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
        view.frame = NSRect(origin: .zero, size: screen.frame.size)
        view.autoresizingMask = [.width, .height]
        self.contentView = view
    }

    required init?(coder: NSCoder) { fatalError("not supported") }
}

final class SnipOverlayView: NSView {
    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?
    private var didStart = false
    private var finished = false
    var mode: CaptureMode = .copy { didSet { needsDisplay = true } }

    /// Вызывается с прямоугольником в локальных координатах вью (nil — отмена) и выбранным режимом.
    var onFinished: ((CGRect?, CaptureMode) -> Void)?
    var onModeChange: ((CaptureMode) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        startPoint = convert(event.locationInWindow, from: nil)
        didStart = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard didStart else { return }
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard didStart, let sp = startPoint else { finish(nil); return }
        let cp = currentPoint ?? sp
        let rect = CGRect(x: min(sp.x, cp.x), y: min(sp.y, cp.y),
                          width: abs(cp.x - sp.x), height: abs(cp.y - sp.y))
        if event.modifierFlags.contains(.option), mode == .copy {
            mode = .translate
        }
        // Слишком маленькое выделение считаем отменой
        finish(rect.width >= 6 && rect.height >= 6 ? rect : nil)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Esc
            finish(nil)
        case 17: // T — переключить режим перевода (независимо от раскладки)
            let next: CaptureMode = (mode == .translate) ? .copy : .translate
            mode = next
            onModeChange?(next)
        case 37: // L — переключить сохранение переносов строк
            let next: CaptureMode = (mode == .keepLineBreaks) ? .copy : .keepLineBreaks
            mode = next
            onModeChange?(next)
        default:
            break
        }
    }

    private func selectionRect() -> CGRect? {
        guard didStart, let sp = startPoint, let cp = currentPoint else { return nil }
        return CGRect(x: min(sp.x, cp.x), y: min(sp.y, cp.y),
                      width: abs(cp.x - sp.x), height: abs(cp.y - sp.y))
    }

    private func finish(_ rect: CGRect?) {
        guard !finished else { return }
        finished = true
        onFinished?(rect, mode)
        window?.orderOut(nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }

        // Затемнение всего экрана
        cg.setFillColor(NSColor.black.withAlphaComponent(Settings.dimOpacity).cgColor)
        cg.fill(bounds)

        if let rect = selectionRect() {
            let cornerRadius: CGFloat = 8
            let frame = rect.insetBy(dx: -0.5, dy: -0.5)
            let path = CGPath(roundedRect: frame, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

            // «Дырка» в затемнении — со скруглёнными углами
            cg.saveGState()
            cg.clip(to: bounds)
            cg.setBlendMode(.clear)
            cg.addPath(path)
            cg.fillPath()
            cg.restoreGState()

            // Рамка: тонкая чёрная пунктирная, со скруглёнными углами
            cg.setStrokeColor(NSColor.black.cgColor)
            cg.setLineWidth(1)
            cg.setLineDash(phase: 0, lengths: [4, 3])
            cg.addPath(path)
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])

            // Подпись с размером области и режимом (если не обычный copy)
            let suffix: String
            switch mode {
            case .copy: suffix = ""
            case .keepLineBreaks: suffix = "  •  Lines"
            case .translate: suffix = "  •  Translate"
            }
            let label = "\(Int(rect.width)) × \(Int(rect.height))\(suffix)"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.white,
            ]
            let str = label as NSString
            let size = str.size(withAttributes: attrs)
            let origin = NSPoint(x: rect.maxX - size.width - 6,
                                 y: rect.maxY + 4 < bounds.maxY - size.height ? rect.maxY + 4 : rect.minY - size.height - 4)
            cg.setFillColor(NSColor.black.withAlphaComponent(0.6).cgColor)
            cg.fill(CGRect(origin: origin, size: size).insetBy(dx: -4, dy: -2))
            str.draw(at: origin, withAttributes: attrs)
        } else {
            // Подсказка, пока выделение не начато
            let hint: String
            let pillColor: NSColor?
            switch mode {
            case .copy:
                hint = "Drag to select text  •  T: Translate  •  L: Keep lines  •  Esc: Cancel"
                pillColor = nil
            case .translate:
                hint = "Mode: Translate (T to toggle)  •  Drag to select  •  Esc: Cancel"
                pillColor = NSColor.systemBlue.withAlphaComponent(0.85)
            case .keepLineBreaks:
                hint = "Mode: Keep line breaks (L to toggle)  •  Drag to select  •  Esc: Cancel"
                pillColor = NSColor.systemTeal.withAlphaComponent(0.85)
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14, weight: .medium),
                .foregroundColor: NSColor.white,
            ]
            let str = hint as NSString
            let size = str.size(withAttributes: attrs)
            let origin = NSPoint(x: bounds.midX - size.width / 2, y: bounds.maxY - 46)
            if let pillColor {
                let bgRect = CGRect(origin: origin, size: size).insetBy(dx: -12, dy: -5)
                let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
                cg.setFillColor(pillColor.cgColor)
                cg.addPath(bgPath)
                cg.fillPath()
            }
            str.draw(at: origin, withAttributes: attrs)
        }
    }
}

// MARK: - Координатор сессии выделения

@MainActor
final class SelectionCoordinator {
    static let shared = SelectionCoordinator()

    private var windows: [NSWindow] = []
    private var continuation: CheckedContinuation<(rect: CGRect, mode: CaptureMode)?, Never>?
    private var resumed = false

    /// Показывает оверлеи на всех экранах и ждёт результат.
    /// Возвращает прямоугольник в CG-координатах (origin — левый верхний угол основного экрана) и выбранный режим, или nil при отмене.
    func select(initialMode: CaptureMode = .copy) async -> (rect: CGRect, mode: CaptureMode)? {
        guard windows.isEmpty else { return nil }

        for screen in NSScreen.screens {
            let view = SnipOverlayView()
            view.mode = initialMode
            view.onModeChange = { [weak self] newMode in
                guard let self else { return }
                for w in self.windows {
                    (w.contentView as? SnipOverlayView)?.mode = newMode
                }
            }
            let window = SnipWindow(screen: screen, view: view)
            view.onFinished = { [weak self, weak view, weak window] localRect, chosenMode in
                guard let self, !self.resumed else { return }
                var result: (rect: CGRect, mode: CaptureMode)?
                if let localRect, let view, let window {
                    let baseRect = view.convert(localRect, to: nil)
                    let appKitRect = window.convertToScreen(baseRect)
                    result = (cgRect(fromAppKitRect: appKitRect), chosenMode)
                }
                self.complete(with: result)
            }
            windows.append(window)
        }

        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let keyWindow = windows.first { NSMouseInRect(mouse, $0.frame, false) } ?? windows.first
        for window in windows where window !== keyWindow {
            window.orderFront(nil)
        }
        if let keyWindow {
            keyWindow.makeKeyAndOrderFront(nil)
            keyWindow.makeFirstResponder(keyWindow.contentView)
        }

        return await withCheckedContinuation { cont in
            continuation = cont
            resumed = false
        }
    }

    private func complete(with result: (rect: CGRect, mode: CaptureMode)?) {
        guard !resumed else { return }
        resumed = true
        let cont = continuation
        continuation = nil
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
        cont?.resume(returning: result)
    }
}

// MARK: - Захват экрана (ScreenCaptureKit — современный API вместо устаревшего CGWindowListCreateImage)

enum ScreenCaptureService {
    static func capture(rect: CGRect) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays
            .filter({ $0.frame.intersects(rect) })
            .max(by: {
                $0.frame.intersection(rect).width * $0.frame.intersection(rect).height
                    < $1.frame.intersection(rect).width * $1.frame.intersection(rect).height
            })
        else {
            throw CaptureError.noDisplayForRect
        }

        let target = rect.intersection(display.frame)
        guard !target.isEmpty else { throw CaptureError.noDisplayForRect }

        // Масштаб экрана, которому принадлежит этот дисплей (сопоставляем по CGDirectDisplayID,
        // т.к. display.frame в CG-координатах, а NSScreen.frame — в AppKit-координатах)
        let scale = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.displayID
        }?.backingScaleFactor ?? 2

        // Фильтр: захват всего экрана дисплея. Важно передать список всех читаемых приложений,
        // иначе фильтр "ничего не захватывает" и SCK падает с ошибкой -3811.
        let filter = SCContentFilter(display: display, including: content.applications, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = target // CG-координаты (левый верхний угол основного экрана)
        config.width = max(1, Int(target.width * scale))
        config.height = max(1, Int(target.height * scale))
        config.showsCursor = false
        config.captureResolution = .best
        // Принудительно SDR-sRGB: на HDR-экранах SCK по умолчанию отдаёт
        // extended sRGB (float), такие кадры Vision иногда не читает
        // (CRImageReaderError код 1)
        config.colorSpaceName = CGColorSpace.sRGB

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

enum CaptureError: LocalizedError {
    case noDisplayForRect
    var errorDescription: String? {
        switch self {
        case .noDisplayForRect: return "Не найден экран для выбранной области"
        }
    }
}

// MARK: - OCR (Vision)

enum OCRService {
    /// Языки, поддерживаемые Vision на этой системе (accurate; запросится один раз)
    private static let supportedLanguages: Set<String> = {
        let request = VNRecognizeTextRequest()
        if let list = try? request.supportedRecognitionLanguages() {
            return Set(list)
        }
        // Консервативный минимум
        return ["en-US", "ru-RU"]
    }()

    /// Предпочтительные языки пользователя, отфильтрованные по поддержке Vision
    /// (сопоставляем по первому компоненту: "ru" ↔ "ru-RU")
    static func userLanguages() -> [String] {
        var result: [String] = []
        for preferred in Locale.preferredLanguages.prefix(3) {
            let prefix = preferred.split(separator: "-").first.map(String.init) ?? preferred
            if let match = supportedLanguages.first(where: { $0 == preferred })
                ?? supportedLanguages.first(where: { $0.split(separator: "-").first.map(String.init) == prefix }) {
                if !result.contains(match) {
                    result.append(match)
                }
            }
        }
        return result
    }

    static func recognize(image: CGImage, preserveLineBreaks: Bool) async throws -> String {
        // ScreenCaptureKit может вернуть кадр в расширенном цветовом пространстве
        // (HDR/EDR) или с нестандартным битовым форматом, который Vision не читает
        // (CRImageReaderError код 1). Перерисовываем в обычный RGBA8-bitmap.
        let normalized = normalizeForVision(image) ?? image
        let observations = try await runRecognition(image: normalized)
        guard !observations.isEmpty else { return "" }

        // 1.1 Умная обрезка: если распознанный текст занимает меньшую часть картинки,
        // второй проход по плотно обрезанной области даёт более аккуратный текст
        // (без мусора по краям и с более надёжной группировкой строк)
        let width = CGFloat(normalized.width)
        let height = CGFloat(normalized.height)
        if let cropRect = smartCropRect(width: width, height: height, observations: observations),
           let croppedImage = cropImage(normalized, to: cropRect) {
            let refined = try? await runRecognition(image: croppedImage)
            if let refined, !refined.isEmpty {
                return assemble(observations: refined,
                                imageWidth: croppedImage.width,
                                imageHeight: croppedImage.height,
                                preserveLineBreaks: preserveLineBreaks)
            }
        }
        return assemble(observations: observations,
                        imageWidth: normalized.width,
                        imageHeight: normalized.height,
                        preserveLineBreaks: preserveLineBreaks)
    }

    /// Распознавание с каскадом попыток:
    /// 1) штатный путь (.accurate на CPU: холодный старт ~0.26с вместо ~63с на ANE и без CRImageReaderError) →
    /// 2) безопасный sRGB без альфы + паддинг мелких областей (CPU .accurate) →
    /// 3) .accurate на ANE/GPU → 4) .fast (CPU / авто) → 5) PNG re-encode + .fast на CPU.
    private static func runRecognition(image: CGImage) async throws -> [VNRecognizedTextObservation] {
        let primaryLevel: VNRequestTextRecognitionLevel = Settings.accurateRecognition ? .accurate : .fast
        do {
            return try await doublePass(image, level: primaryLevel, cpuOnly: true)
        } catch {
            var lastError = error
            let nsError = error as NSError
            guard isReaderError(nsError) else { throw error }
            logReaderFailure(image, stage: "primary", error: nsError)

            let safeImage = padIfSmall(normalizeForVision(image) ?? image)
            let attempts: [(stage: String, img: CGImage, level: VNRequestTextRecognitionLevel, cpuOnly: Bool)] = [
                ("safe-cpu-accurate", safeImage, .accurate, true),
                ("ane-accurate", safeImage, .accurate, false),
                ("cpu-fast", safeImage, .fast, true),
                ("fast", safeImage, .fast, false),
            ]
            for attempt in attempts {
                do {
                    return try await doublePass(attempt.img, level: attempt.level, cpuOnly: attempt.cpuOnly)
                } catch {
                    lastError = error
                    let err = error as NSError
                    guard isReaderError(err) else { throw error }
                    logReaderFailure(attempt.img, stage: attempt.stage, error: err)
                }
            }
            if let repacked = reEncodeAsPNG(safeImage) {
                return try await doublePass(repacked, level: .fast, cpuOnly: true)
            }
            throw lastError
        }
    }

    private static func doublePass(_ image: CGImage,
                                   level: VNRequestTextRecognitionLevel,
                                   cpuOnly: Bool) async throws -> [VNRecognizedTextObservation] {
        var observations = try await perform(image: image, languages: userLanguages(), level: level, cpuOnly: cpuOnly)
        if observations.isEmpty {
            observations = try await perform(image: image, languages: [], level: level, cpuOnly: cpuOnly)
        }
        return observations
    }

    private static func isReaderError(_ nsError: NSError) -> Bool {
        nsError.domain.contains("TextRecognition") ||
            nsError.localizedDescription.contains("CRImageReaderError")
    }

    /// Диагностика без пользовательского текста: только параметры изображения
    private static func logReaderFailure(_ image: CGImage, stage: String, error: NSError) {
        let cs = image.colorSpace.map { String(describing: $0.name) } ?? "nil"
        NSLog("Tomass: vision reader error [\(stage)] \(image.width)x\(image.height) bpp=\(image.bitsPerPixel) alpha=\(image.alphaInfo.rawValue) cs=\(cs) domain=\(error.domain) code=\(error.code)")
    }

    /// Перерисовка изображения в стандартный формат: sRGB, 8 бит/канал, без альфы (noneSkipLast) —
    /// устраняет проблемы с HDR/float и альфа-каналом в Vision.
    private static func normalizeForVision(_ image: CGImage) -> CGImage? {
        guard image.width > 0, image.height > 0 else { return nil }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .none // только смена формата, без масштабирования
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }

    /// Если выделенная область слишком маленькая или узкая (< 64 px),
    /// дополняем белыми полями, чтобы CRImageReader не отклонял буфер.
    private static func padIfSmall(_ image: CGImage) -> CGImage {
        let minSide = 64
        guard image.width < minSide || image.height < minSide else { return image }
        let newW = max(minSide, image.width + 16)
        let newH = max(minSide, image.height + 16)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: newW, height: newH,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return image }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: newW, height: newH))
        let x = (newW - image.width) / 2
        let y = (newH - image.height) / 2
        ctx.draw(image, in: CGRect(x: x, y: y, width: image.width, height: image.height))
        return ctx.makeImage() ?? image
    }

    /// Полный re-encode через PNG: кодек пересобирает пиксели заново,
    /// отбрасывая любые особенности исходного буфера (HDR, float, IOSurface)
    private static func reEncodeAsPNG(_ image: CGImage) -> CGImage? {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .png, properties: [:]),
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Прямоугольник второго прохода по объединению bounding box'ов распознанного текста
    /// (нормализованные, origin — левый нижний угол). nil — обрезка не нужна.
    private static func smartCropRect(width: CGFloat, height: CGFloat, observations: [VNRecognizedTextObservation]) -> CGRect? {
        guard width > 0, height > 0 else { return nil }
        var unionRect = CGRect.null
        for obs in observations {
            unionRect = unionRect.union(obs.boundingBox)
        }
        guard unionRect != .null, !unionRect.isEmpty else { return nil }

        let pad: CGFloat = 0.03
        let minX = max(0, unionRect.minX - pad)
        let minY = max(0, unionRect.minY - pad)
        let maxX = min(1, unionRect.maxX + pad)
        let maxY = min(1, unionRect.maxY + pad)
        let rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        // Если текст занимает основную часть изображения — второй проход не окупается
        if rect.width >= 0.75 && rect.height >= 0.75 { return nil }
        return rect
    }

    /// Обрезка CGImage по нормализованному прямоугольнику (origin — левый нижний угол,
    /// как во фреймворке Vision: у CGImage пиксели отсчитываются сверху)
    private static func cropImage(_ image: CGImage, to normalizedRect: CGRect) -> CGImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let x = Int((normalizedRect.minX * w).rounded(.up))
        let yTop = Int(((1 - normalizedRect.maxY) * h).rounded(.up))
        let width = Int((normalizedRect.width * w).rounded(.down))
        let height = Int((normalizedRect.height * h).rounded(.down))
        guard width >= 16, height >= 16,
              x + width <= image.width, yTop + height <= image.height
        else { return nil }
        return image.cropping(to: CGRect(x: x, y: yTop, width: width, height: height))
    }

    static func perform(image: CGImage,
                        languages: [String],
                        level: VNRequestTextRecognitionLevel = Settings.accurateRecognition ? .accurate : .fast,
                        cpuOnly: Bool = true) async throws -> [VNRecognizedTextObservation] {
        // Ящик для ссылки на request: отмена из другого потока должна уметь
        // прервать уже запущенный Vision-запрос
        final class RequestBox: @unchecked Sendable {
            private let lock = NSLock()
            private var request: VNRecognizeTextRequest?
            func set(_ r: VNRecognizeTextRequest) {
                lock.lock(); defer { lock.unlock() }
                request = r
            }
            func cancel() {
                lock.lock(); defer { lock.unlock() }
                request?.cancel()
            }
        }
        let box = RequestBox()

        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { cont in
                // Гарантия однократного завершения continuation
                final class ResumeOnce: @unchecked Sendable {
                    private let lock = NSLock()
                    private var done = false
                    func run(_ body: () -> Void) {
                        lock.lock()
                        defer { lock.unlock() }
                        guard !done else { return }
                        done = true
                        body()
                    }
                }
                let once = ResumeOnce()

                let request = VNRecognizeTextRequest { req, error in
                    once.run {
                        if let error {
                            cont.resume(throwing: error)
                            return
                        }
                        cont.resume(returning: (req.results as? [VNRecognizedTextObservation]) ?? [])
                    }
                }
                request.recognitionLevel = level
                request.usesLanguageCorrection = Settings.languageCorrection
                if cpuOnly,
                   let cpu = MLComputeDevice.allComputeDevices.first(where: {
                       if case .cpu = $0 { return true }
                       return false
                   }) {
                    request.setComputeDevice(cpu, for: .main)
                }
                if !languages.isEmpty {
                    request.recognitionLanguages = languages
                }
                box.set(request)

                // Отмена могла случиться раньше, чем request создан
                if Task.isCancelled {
                    once.run {
                        request.cancel()
                        cont.resume(throwing: CancellationError())
                    }
                    return
                }

                DispatchQueue.global(qos: .userInitiated).async {
                    let handler = VNImageRequestHandler(cgImage: image, options: [:])
                    do { try handler.perform([request]) }
                    catch { once.run { cont.resume(throwing: error) } }
                }
            }
        }, onCancel: {
            // Пользователь нажал хоткей во время прогрева — отменяем Vision-запрос:
            // он немедленно освобождает очередь распознавания для реального захвата
            box.cancel()
        })
    }

    private struct Fragment {
        let rect: CGRect // пиксели, origin — левый верхний угол
        let text: String
    }

    /// Собирает строки из наблюдений: фрагменты на одной высоте объединяются пробелом,
    /// между строками — перенос (если preserveLineBreaks).
    private static func assemble(observations: [VNRecognizedTextObservation], imageWidth: Int, imageHeight: Int, preserveLineBreaks: Bool) -> String {
        let w = CGFloat(imageWidth)
        let h = CGFloat(imageHeight)

        var fragments: [Fragment] = []
        for obs in observations {
            guard let candidate = obs.topCandidates(1).first, !candidate.string.isEmpty else { continue }
            let bb = obs.boundingBox // нормализованный, origin — левый нижний угол
            let rect = CGRect(x: bb.origin.x * w,
                              y: (1 - bb.origin.y - bb.height) * h,
                              width: bb.width * w,
                              height: bb.height * h)
            fragments.append(Fragment(rect: rect, text: candidate.string))
        }
        guard !fragments.isEmpty else { return "" }

        fragments.sort {
            $0.rect.midY == $1.rect.midY ? $0.rect.minX < $1.rect.minX : $0.rect.midY < $1.rect.midY
        }

        // Группировка в строки
        var lines: [[Fragment]] = []
        var current: [Fragment] = []
        var anchorMidY: CGFloat = 0
        var anchorHeight: CGFloat = 0
        for fragment in fragments {
            if !current.isEmpty {
                let tolerance = 0.7 * max(anchorHeight, fragment.rect.height)
                if abs(fragment.rect.midY - anchorMidY) <= tolerance {
                    current.append(fragment)
                    continue
                }
                lines.append(current)
                current = []
            }
            current = [fragment]
            anchorMidY = fragment.rect.midY
            anchorHeight = fragment.rect.height
        }
        if !current.isEmpty { lines.append(current) }

        let lineTexts = lines.map { line -> String in
            let sorted = line.sorted { $0.rect.minX < $1.rect.minX }
            var text = sorted.map(\.text).joined(separator: " ")
            while text.contains("  ") { text = text.replacingOccurrences(of: "  ", with: " ") }
            return text.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }

        return preserveLineBreaks ? lineTexts.joined(separator: "\n") : lineTexts.joined(separator: " ")
    }
}

// MARK: - HUD-уведомление

/// Успешное уведомление: чёрные буквы «Copied!» на прозрачном фоне, по центру экрана.
final class CopiedLabelView: NSView {
    private let text: String

    init(text: String) {
        self.text = text
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override func draw(_ dirtyRect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 44, weight: .semibold),
            .foregroundColor: NSColor.black,
        ]
        let str = text as NSString
        let size = str.size(withAttributes: attrs)

        // Лёгкая белая «подложка»-тень, чтобы текст читался на любом фоне
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.white.withAlphaComponent(0.85)
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = .zero
        var attrs2 = attrs
        attrs2[.shadow] = shadow
        str.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
                 withAttributes: attrs2)
    }
}

final class HudView: NSView {
    let message: String

    init(message: String) {
        self.message = message
        super.init(frame: NSRect(x: 0, y: 0, width: 10, height: 44))
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = CGPath(roundedRect: rect, cornerWidth: 9, cornerHeight: 9, transform: nil)
        cg.setFillColor(NSColor(red: 0.55, green: 0.16, blue: 0.14, alpha: 0.95).cgColor)
        cg.addPath(path)
        cg.fillPath()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let str = message as NSString
        let size = str.size(withAttributes: attrs)
        str.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }
}

@MainActor
final class Hud {
    static let shared = Hud()
    private var panel: NSPanel?

    func show(_ message: String, success: Bool) {
        panel?.orderOut(nil)
        panel = nil

        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main ?? NSScreen.screens.first
        else { return }
        let panel: NSPanel
        if success {
            // По центру экрана, только чёрный текст на прозрачном фоне
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 44, weight: .semibold),
                .foregroundColor: NSColor.black,
            ]
            let size = (message as NSString).size(withAttributes: attrs)
            let padded = NSSize(width: max(160, size.width + 60), height: 80)
            let center = screen.visibleFrame.midX - padded.width / 2
            let centerY = screen.visibleFrame.midY - padded.height / 2
            panel = NSPanel(contentRect: NSRect(origin: NSPoint(x: center, y: centerY), size: padded),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            panel.level = .floating
            // Показываться в любом Space, включая полноэкранные приложения
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.contentView = CopiedLabelView(text: message)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            // Плавный вход 0.4 с → пауза → плавный выход 0.4 с
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.4
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().alphaValue = 1
            }
        } else {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]
            let textWidth = (message as NSString).size(withAttributes: attrs).width
            let size = NSSize(width: max(180, textWidth + 44), height: 40)
            let origin = NSPoint(x: screen.visibleFrame.midX - size.width / 2,
                                 y: screen.visibleFrame.minY + 18)
            panel = NSPanel(contentRect: NSRect(origin: origin, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.contentView = HudView(message: message)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 1
            }
        }
        let displayDuration = success ? Settings.hudDuration : max(Settings.hudDuration, 2.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 + displayDuration) { [weak panel] in
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.4
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel?.animator().alphaValue = 0
            }, completionHandler: {
                panel?.orderOut(nil)
            })
        }
        self.panel = panel
    }
}

// MARK: - Прогрев при запуске

/// Первый вызов SCShareableContent и первое распознавание Vision дорогие:
/// система компилирует OCR-модели под языки распознавания — на реальном тексте
/// это занимало ~50 секунд. Поэтому при старте прогреваем движок в фоне
/// на СГЕНЕРИРОВАННОЙ картинке с текстом (пустая белая не запускает загрузку моделей).
enum Warmup {
    @MainActor private static var task: Task<Void, Never>?
    @MainActor private static var isCompleted = false

    /// Стартует прогрев в фоне (вызывается при запуске и после выдачи разрешения)
    @MainActor
    static func start() {
        guard !isCompleted, task == nil else { return }
        // userInitiated: на Apple Silicon .utility уходит на E-ядра и сильно тормозит компиляцию моделей
        task = Task.detached(priority: .userInitiated) {
            await run()
        }
    }

    /// Прерывает прогрев: пользователь нажал хоткей — реальный захват
    /// должен пойти первым, а не ждать конца прогрева.
    @MainActor
    static func interrupt() {
        guard let task else { return }
        task.cancel()
        self.task = nil
        NSLog("Tomass: warmup interrupted by user capture")
    }

    @MainActor private static func finishTask(completed: Bool) {
        if completed { isCompleted = true }
        task = nil
    }

    static func run() async {
        var completed = false
        defer {
            let done = completed
            Task { @MainActor in finishTask(completed: done) }
        }
        guard let image = renderSampleText() else { return }
        if Task.isCancelled { return }

        // Греем ScreenCaptureKit и основной OCR-путь (combined userLanguages) параллельно,
        // без лишних последовательных прогонов по каждому языку отдельно.
        let languages = OCRService.userLanguages()
        let start = Date()
        async let shareableContent: Void = {
            _ = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }()
        _ = try? await OCRService.perform(image: image, languages: languages)
        _ = await shareableContent
        NSLog("Tomass: warmup(combined) \(String(format: "%.1f", Date().timeIntervalSince(start)))s")
        if !Task.isCancelled {
            completed = true
        }
    }

    /// Рисуем «настоящий» текст (латиница + кириллица + цифры), чтобы Vision
    /// прошёл полный путь распознавания и загрузил/скомпилировал модели.
    private static func renderSampleText() -> CGImage? {
        let size = CGSize(width: 560, height: 140)
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 30, weight: .regular),
            .foregroundColor: NSColor.black,
        ]
        let text = NSAttributedString(string: "Tomass warmup 0123456789 Раз Два Три Тест", attributes: attrs)
        let line = CTLineCreateWithAttributedString(text)
        ctx.textPosition = CGPoint(x: 20, y: 55)
        CTLineDraw(line, ctx)
        return ctx.makeImage()
    }
}

// MARK: - HUD «Recognizing…» (появляется, если OCR дольше секунды)

final class ProgressView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 130, height: 26))
        wantsLayer = true

        let spinner = NSProgressIndicator()
        spinner.isIndeterminate = true
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)
        spinner.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        spinner.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12).isActive = true
        spinner.startAnimation(nil)

        let label = NSTextField(labelWithString: "Recognizing…")
        label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        label.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        label.leadingAnchor.constraint(equalTo: spinner.trailingAnchor, constant: 8).isActive = true
        label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil)
        cg.setFillColor(NSColor.black.withAlphaComponent(0.7).cgColor)
        cg.addPath(path)
        cg.fillPath()
    }
}

@MainActor
final class ProgressHud {
    static let shared = ProgressHud()

    private var panel: NSPanel?
    private var revealWorkItem: DispatchWorkItem?

    /// cgRect — прямоугольник выделения в CG-координатах (origin — левый верхний угол экрана)
    func show(near cgRect: CGRect) {
        hide()
        let size = NSSize(width: 130, height: 26)
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 0
        let appKitBottom = primaryMaxY - (cgRect.minY + cgRect.height)
        let origin = NSPoint(x: cgRect.midX - size.width / 2,
                             y: appKitBottom + cgRect.height / 2 - size.height / 2)

        let panel = NSPanel(contentRect: NSRect(origin: origin, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.contentView = ProgressView()
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        // Показывается только если OCR идёт дольше секунды
        let reveal = DispatchWorkItem { [weak panel] in
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel?.animator().alphaValue = 1
            }
        }
        revealWorkItem = reveal
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: reveal)
        self.panel = panel
    }

    func hide() {
        revealWorkItem?.cancel()
        revealWorkItem = nil
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: { panel.orderOut(nil) })
        self.panel = nil
    }
}

// MARK: - Контроллер сценария «выделить → распознать → скопировать»

@MainActor
final class TextCaptureController {
    static let shared = TextCaptureController()

    private var previousApp: NSRunningApplication?

    func captureText(preserveLineBreaks: Bool) {
        startCapture(initialMode: preserveLineBreaks ? .keepLineBreaks : .copy)
    }

    /// Хоткей перевода: выделить область → OCR → перевод → окно у курсора
    func captureAndTranslate() {
        startCapture(initialMode: .translate)
    }

    private func startCapture(initialMode: CaptureMode) {
        NSLog("Tomass: preflightScreenCapture=\(CGPreflightScreenCaptureAccess())")
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            Hud.shared.show("Grant Screen Recording permission and restart the app", success: false)
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        // Прерываем прогрев OCR (если идёт): реальный захват должен пойти первым,
        // а не ждать в очереди Vision за «разогрелочным» распознаванием
        Warmup.interrupt()
        Task { @MainActor in
            guard let selection = await SelectionCoordinator.shared.select(initialMode: initialMode) else {
                self.restoreFocus()
                return
            }
            await self.process(rect: selection.rect,
                               translate: selection.mode == .translate,
                               preserveLineBreaks: selection.mode == .keepLineBreaks)
        }
    }

    private func process(rect: CGRect, translate: Bool = false, preserveLineBreaks: Bool = false) async {
        var keepsFocusInPopup = false
        defer {
            if !keepsFocusInPopup {
                restoreFocus()
            }
            // Захват, прервавший прогрев, сам скомпилировал модель основного
            // пути — добиваем оставшиеся языки, раз пользователь уже занят результатом
            Warmup.start()
        }
        // Отладочное логирование — ТОЛЬКО по явному запросу (TOMASS_DEBUG=1).
        // По умолчанию на диск ничего не пишется: распознанный текст — данные
        // пользователя, им не место в журналах (Consent принцип приватности).
        let debug: Bool = ProcessInfo.processInfo.environment["TOMASS_DEBUG"] == "1"
        func dbg(_ line: String) {
            guard debug else { return }
            NSLog("Tomass[debug]: %@", line)
        }
        dbg("process start rect=\(rect) mode=\(translate ? "translate" : "copy")")
        ProgressHud.shared.show(near: rect)
        do {
            let image = try await ScreenCaptureService.capture(rect: rect)
            dbg("image=\(image.width)x\(image.height)")
            // В режиме перевода переносы строк сохраняем — так перевод читается лучше
            let text = try await OCRService.recognize(image: image,
                                                      preserveLineBreaks: translate ? true : preserveLineBreaks)
            // Размер и счётчик — можно; сам текст на диск и в консоль не пишем
            dbg("ocrLength=\(text.count) chars")
            ProgressHud.shared.hide()
            if text.isEmpty {
                NSSound.beep()
                Hud.shared.show("No text found — try a larger area", success: false)
                return
            }
            if translate {
                // Мгновенно показываем окно с оригиналом и спиннером, затем подставляем перевод.
                // Буфер обмена не трогаем — там остаётся то, что было.
                keepsFocusInPopup = true
                let token = TranslatePopupController.shared.showLoading(original: text) { [weak self] in
                    self?.restoreFocus()
                }
                do {
                    let translated = try await TranslateController.shared.translate(text)
                    dbg("translatedLength=\(translated.count) chars")
                    TranslatePopupController.shared.finishLoading(token: token, translated: translated)
                } catch {
                    TranslatePopupController.shared.failLoading(
                        token: token,
                        message: "Could not translate: \(error.localizedDescription)"
                    )
                }
                return
            }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            let ok = pasteboard.setString(text, forType: .string)
            dbg("pasteboard ok=\(ok)")
            Hud.shared.show("Copied!", success: true)
        } catch {
            ProgressHud.shared.hide()
            NSSound.beep()
            let nsError = error as NSError
            let details = "Ошибка: \(nsError.domain) код \(nsError.code) — \(error.localizedDescription)"
            NSLog("Tomass: \(details)")
            dbg(details)
            Hud.shared.show(details.count > 90 ? String(details.prefix(90)) : details, success: false)
        }
    }

    private func restoreFocus() {
        previousApp?.activate()
        previousApp = nil
    }
}
