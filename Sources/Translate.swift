import AppKit
import NaturalLanguage
import Translation

// MARK: - Языки перевода

enum TranslateLanguages {
    static let list: [(code: String, name: String)] = [
        ("ru", "Русский"),
        ("en", "English"),
        ("de", "Deutsch"),
        ("fr", "Français"),
        ("es", "Español"),
        ("it", "Italiano"),
        ("pt", "Português"),
        ("uk", "Українська"),
        ("pl", "Polski"),
        ("nl", "Nederlands"),
        ("tr", "Türkçe"),
        ("cs", "Čeština"),
        ("sv", "Svenska"),
        ("el", "Ελληνικά"),
        ("ar", "العربية"),
        ("he", "עברית"),
        ("hi", "हिन्दी"),
        ("th", "ไทย"),
        ("vi", "Tiếng Việt"),
        ("id", "Indonesia"),
        ("zh-Hans", "中文 (简体)"),
        ("zh-Hant", "中文 (繁體)"),
        ("ja", "日本語"),
        ("ko", "한국어"),
    ]

    static func name(for code: String) -> String {
        list.first(where: { $0.code == code })?.name ?? code
    }

    /// Эндпоинт Google использует несколько иные коды для отдельных языков
    static func googleCode(for code: String) -> String {
        switch code {
        case "zh-Hans": return "zh-CN"
        case "zh-Hant": return "zh-TW"
        case "he": return "iw"
        default: return code
        }
    }
}

// MARK: - Ошибки перевода

enum TranslateError: LocalizedError {
    case engineUnavailable
    case cannotDetectSource
    case httpStatus(Int)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .engineUnavailable:
            return "Apple Translation requires macOS 26+ — choose Google in Settings"
        case .cannotDetectSource:
            return "Could not detect source language"
        case .httpStatus(let code):
            return "Network error: HTTP \(code) (Google Translate)"
        case .badResponse:
            return "Could not parse translation response"
        }
    }
}

// MARK: - Движки перевода

enum GoogleTranslation {
    /// Неофициальный, но стабильный web-эндпоинт Google Translate (client=gtx).
    /// sl=auto — исходный язык определяется автоматически. Работает на macOS 14+.
    static func translate(_ text: String, target code: String) async throws -> String {
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: TranslateLanguages.googleCode(for: code)),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text),
        ]
        guard let url = comps.url else { throw TranslateError.badResponse }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw TranslateError.httpStatus(http.statusCode)
        }
        // Формат ответа: [[["перевод","оригинал",...],["...",...]], null, ...]
        let json = try JSONSerialization.jsonObject(with: data) as? [Any]
        guard let segments = json?.first as? [Any] else { throw TranslateError.badResponse }
        var result = ""
        for segment in segments {
            if let pair = segment as? [Any], let piece = pair.first as? String {
                result += piece
            }
        }
        guard !result.isEmpty else { throw TranslateError.badResponse }
        return result
    }
}

@available(macOS 26.0, *)
enum AppleTranslation {
    /// Встроенный системный перевод: офлайн, без интернета.
    /// В SDK 26 у TranslationSession остался только инициализатор с уже
    /// УСТАНОВЛЕННЫМ исходным языком, поэтому автоопределение языка делаем сами
    /// (NLLanguageRecognizer). Если языковая пара не установлена — init бросит
    /// ошибку; пользователь может переключиться на Google в настройках.
    static func translate(_ text: String, target code: String) async throws -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 1)
        let best = hypotheses.max(by: { $0.value < $1.value })
        guard let best, best.value >= 0.25 else {
            throw TranslateError.cannotDetectSource
        }
        let sourceCode = best.key.rawValue
        let sourceBase = sourceCode.split(separator: "-").first.map(String.init) ?? sourceCode
        let targetBase = code.split(separator: "-").first.map(String.init) ?? code
        if sourceCode == code || (sourceBase == targetBase && sourceBase != "zh") {
            return text
        }
        let source = Locale.Language(identifier: sourceCode)
        let session = TranslationSession(installedSource: source,
                                         target: Locale.Language(identifier: code))
        let response = try await session.translate(text)
        return response.targetText
    }
}

// MARK: - Контроллер перевода

@MainActor
final class TranslateController {
    static let shared = TranslateController()

    /// Переводит текст по настройкам (движок + целевой язык).
    func translate(_ text: String) async throws -> String {
        try await translate(text, target: Settings.translateTarget, engine: Settings.translateEngine)
    }

    /// Перевод на конкретный язык выбранным движком (окно перевода меняет язык «на лету»)
    func translate(_ text: String, target: String, engine: String) async throws -> String {
        switch engine {
        case "google":
            return try await GoogleTranslation.translate(text, target: target)
        default:
            if #available(macOS 26.0, *) {
                return try await AppleTranslation.translate(text, target: target)
            }
            throw TranslateError.engineUnavailable
        }
    }
}

// MARK: - Окно перевода у курсора

/// Безрамочная панель; Esc закрывает, клик вне окна закрывает (resignKey).
final class TranslatePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class TranslatePopupController: NSObject, NSWindowDelegate {
    static let shared = TranslatePopupController()

    private let contentWidth: CGFloat = 380
    private var panel: TranslatePanel?
    private var original = ""
    private var originalTextView: NSTextView?
    private var originalScroll: NSScrollView?
    private var origHeightConstraint: NSLayoutConstraint?
    private var textView: NSTextView?
    private var translatedScroll: NSScrollView?
    private var transHeightConstraint: NSLayoutConstraint?
    private var loadingRow: NSStackView?
    private var loadingSpinner: NSProgressIndicator?
    private var languagePopup: NSPopUpButton?
    private var copyButton: NSButton?
    /// Точка-«якорь» верхнего левого угла окна (AppKit-координаты), чтобы при
    /// обновлении текста и смене языка окно не прыгало.
    private var anchorTopLeft = NSPoint.zero
    private var escMonitor: Any?
    /// Отменяет устаревшие ответы перевода, когда пользователь закрыл окно или сменил язык
    private var retranslateToken = 0
    private var onClose: (() -> Void)?

    /// Мгновенно показывает окно с оригиналом и крутящимся индикатором перевода.
    /// Возвращает токен, по которому затем вызывается `finishLoading` / `failLoading`.
    @discardableResult
    func showLoading(original: String, onClose: (() -> Void)? = nil) -> Int {
        retranslateToken += 1
        let token = retranslateToken
        self.original = original
        self.onClose = onClose
        if panel == nil {
            buildPanel(original: original, translated: nil)
        } else {
            if let idx = TranslateLanguages.list.firstIndex(where: { $0.code == Settings.translateTarget }) {
                languagePopup?.selectItem(at: idx)
            }
            applyState(original: original, translated: nil, loading: true)
        }
        installEscMonitor()
        return token
    }

    func finishLoading(token: Int, translated: String) {
        guard token == retranslateToken, panel != nil else { return }
        applyState(original: original, translated: translated, loading: false)
    }

    func failLoading(token: Int, message: String) {
        guard token == retranslateToken, panel != nil else { return }
        applyState(original: original, translated: message, loading: false)
    }

    /// Показывает оригинал и готовый перевод у курсора.
    func show(original: String, translated: String, onClose: (() -> Void)? = nil) {
        let token = showLoading(original: original, onClose: onClose)
        finishLoading(token: token, translated: translated)
    }

    private func makeTextView(font: NSFont, color: NSColor) -> NSTextView {
        let innerWidth = contentWidth - 24
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: innerWidth, height: 24))
        tv.isEditable = false
        tv.isSelectable = true // текст можно выделить мышью и скопировать вручную
        tv.drawsBackground = false
        tv.font = font
        tv.textColor = color
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.containerSize = NSSize(width: innerWidth, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.lineFragmentPadding = 0
        return tv
    }

    private func makeScrollView(documentView: NSTextView) -> NSScrollView {
        let scroll = NSScrollView(frame: .zero)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = documentView
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        return scroll
    }

    private func buildPanel(original: String, translated: String?) {
        let visual = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: contentWidth, height: 140))
        visual.material = .hudWindow
        visual.blendingMode = .behindWindow
        visual.state = .active
        visual.wantsLayer = true
        visual.layer?.cornerRadius = 10
        visual.layer?.masksToBounds = true

        let origTV = makeTextView(font: NSFont.systemFont(ofSize: 12), color: .secondaryLabelColor)
        originalTextView = origTV
        let origScroll = makeScrollView(documentView: origTV)
        originalScroll = origScroll
        let origHC = origScroll.heightAnchor.constraint(equalToConstant: 24)
        origHC.isActive = true
        origHeightConstraint = origHC

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.translatesAutoresizingMaskIntoConstraints = false
        loadingSpinner = spinner

        let loadingLabel = NSTextField(labelWithString: "Translating…")
        loadingLabel.font = NSFont.systemFont(ofSize: 13)
        loadingLabel.textColor = .secondaryLabelColor

        let lRow = NSStackView(views: [spinner, loadingLabel])
        lRow.orientation = .horizontal
        lRow.alignment = .centerY
        lRow.spacing = 8
        lRow.translatesAutoresizingMaskIntoConstraints = false
        lRow.heightAnchor.constraint(equalToConstant: 26).isActive = true
        loadingRow = lRow

        let tv = makeTextView(font: NSFont.systemFont(ofSize: 14), color: .labelColor)
        textView = tv
        let transScroll = makeScrollView(documentView: tv)
        translatedScroll = transScroll
        let transHC = transScroll.heightAnchor.constraint(equalToConstant: 28)
        transHC.isActive = true
        transHeightConstraint = transHC

        let langPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for entry in TranslateLanguages.list {
            langPopup.addItem(withTitle: entry.name)
            langPopup.lastItem?.representedObject = entry.code
        }
        langPopup.selectItem(at: TranslateLanguages.list.firstIndex(where: { $0.code == Settings.translateTarget }) ?? 0)
        langPopup.target = self
        langPopup.action = #selector(languageChanged(_:))
        langPopup.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        languagePopup = langPopup

        let copyBtn = NSButton(title: "Copy", target: self, action: #selector(copyTranslated(_:)))
        copyBtn.bezelStyle = .rounded
        copyBtn.controlSize = .small
        copyButton = copyBtn

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let hint = NSTextField(labelWithString: "Esc — close")
        hint.font = NSFont.systemFont(ofSize: 10.5)
        hint.textColor = .secondaryLabelColor

        let footer = NSStackView(views: [langPopup, copyBtn, spacer, hint])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let mainStack = NSStackView(views: [origScroll, sep, lRow, transScroll, footer])
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 8
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        visual.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: visual.topAnchor, constant: 12),
            mainStack.leadingAnchor.constraint(equalTo: visual.leadingAnchor, constant: 12),
            mainStack.trailingAnchor.constraint(equalTo: visual.trailingAnchor, constant: -12),
            mainStack.bottomAnchor.constraint(equalTo: visual.bottomAnchor, constant: -10),
            origScroll.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            sep.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            transScroll.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
        ])

        let panel = TranslatePanel(contentRect: NSRect(x: 0, y: 0, width: contentWidth, height: 140),
                                   styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        panel.level = .floating
        // Окно видно в любом Space, включая полноэкранные приложения
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = visual

        self.panel = panel
        applyState(original: original, translated: translated, loading: translated == nil)
        positionPanel(panel)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Обновляет содержимое и подгоняет высоту окна без наложений (Auto Layout)
    private func applyState(original: String, translated: String?, loading: Bool) {
        let innerWidth = contentWidth - 24
        originalTextView?.string = original
        originalTextView?.scrollRangeToVisible(NSRange(location: 0, length: 0))
        let origMetrics = measuredHeight(text: original, font: NSFont.systemFont(ofSize: 12),
                                         width: innerWidth, minHeight: 18, maxHeight: 120)
        origHeightConstraint?.constant = origMetrics.height
        originalScroll?.hasVerticalScroller = origMetrics.needsScroll

        let middleHeight: CGFloat
        if loading {
            loadingRow?.isHidden = false
            loadingSpinner?.startAnimation(nil)
            translatedScroll?.isHidden = true
            copyButton?.isEnabled = false
            textView?.string = ""
            middleHeight = 26
        } else {
            loadingSpinner?.stopAnimation(nil)
            loadingRow?.isHidden = true
            translatedScroll?.isHidden = false
            let text = translated ?? ""
            textView?.string = text
            textView?.scrollRangeToVisible(NSRange(location: 0, length: 0))
            copyButton?.isEnabled = !text.isEmpty
            let transMetrics = measuredHeight(text: text, font: NSFont.systemFont(ofSize: 14),
                                              width: innerWidth, minHeight: 22, maxHeight: 280)
            transHeightConstraint?.constant = transMetrics.height
            translatedScroll?.hasVerticalScroller = transMetrics.needsScroll
            middleHeight = transMetrics.height
        }

        // top(12) + orig + gap(8) + sep(1) + gap(8) + middle + gap(8) + footer(26) + bottom(10)
        let totalHeight = 12 + origMetrics.height + 8 + 1 + 8 + middleHeight + 8 + 26 + 10
        if let p = panel {
            p.setContentSize(NSSize(width: contentWidth, height: totalHeight))
            p.contentView?.layoutSubtreeIfNeeded()
            if anchorTopLeft != .zero {
                p.setFrameTopLeftPoint(anchorTopLeft)
            }
        }
    }

    /// Высота текста при переносе по заданной ширине (обрезаем сверху и снизу лимитами)
    private func measuredHeight(text: String, font: NSFont, width: CGFloat,
                                minHeight: CGFloat, maxHeight: CGFloat) -> (height: CGFloat, needsScroll: Bool) {
        let storage = NSTextStorage(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        _ = manager.glyphRange(for: container)
        let used = ceil(manager.usedRect(for: container).height) + 4
        return (min(max(used, minHeight), maxHeight), used > maxHeight)
    }

    /// Ставит окно рядом с курсором, не вылезая за границы экрана
    private func positionPanel(_ panel: NSPanel) {
        let size = panel.frame.size
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        var origin = NSPoint(x: mouse.x + 16, y: mouse.y - size.height - 16)
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        if origin.y < visible.minY + 8 { origin.y = mouse.y + 16 } // снизу не влезает — над курсором
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        anchorTopLeft = NSPoint(x: origin.x, y: origin.y + size.height)
        panel.setFrameTopLeftPoint(anchorTopLeft)
    }

    @objc private func copyTranslated(_ sender: NSButton) {
        guard let text = textView?.string, !text.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        Hud.shared.show("Copied!", success: true)
    }

    /// Смена целевого языка кнопкой в самом окне — тут же перезапрашиваем перевод
    @objc private func languageChanged(_ sender: NSPopUpButton) {
        guard let code = sender.selectedItem?.representedObject as? String else { return }
        Settings.translateTarget = code
        retranslate()
    }

    private func retranslate() {
        retranslateToken += 1
        let token = retranslateToken
        let target = Settings.translateTarget
        applyState(original: original, translated: nil, loading: true)
        Task { @MainActor in
            do {
                let result = try await TranslateController.shared.translate(original, target: target,
                                                                            engine: Settings.translateEngine)
                self.finishLoading(token: token, translated: result)
            } catch {
                // Текст оригинала на диске и в консоль не пишем — только диагностика
                self.failLoading(token: token, message: "Could not translate: \(error.localizedDescription)")
            }
        }
    }

    func close() {
        retranslateToken += 1
        if let monitor = escMonitor {
            NSEvent.removeMonitor(monitor)
            escMonitor = nil
        }
        panel?.delegate = nil
        panel?.orderOut(nil)
        panel = nil
        let cb = onClose
        onClose = nil
        cb?()
    }

    private func installEscMonitor() {
        guard escMonitor == nil else { return }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.panel != nil {
                self?.close()
                return nil // глотаем Esc, чтобы он не дошёл до текстового вью
            }
            return event
        }
    }

    // MARK: NSWindowDelegate — закрытие по клику вне окна

    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}
