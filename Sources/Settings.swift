import AppKit
import Carbon.HIToolbox
import ServiceManagement

// MARK: - Настройки

enum Settings {
    // Отдельная постоянная domain (не зависит от bundle id сборки).
    private static let defaults = UserDefaults(suiteName: "ru.local.tomass.settings") ?? .standard

    // Параметры движка (UI для них не показываем — рабочие дефолты)
    static let hudDuration: Double = 0.5
    static let dimOpacity: Double = 0.25
    static let accurateRecognition = true
    static let languageCorrection = true

    // Хоткей захвата (Carbon-код клавиши + маска модификаторов)
    static var hotkeyKeyCode: UInt32 {
        get { (defaults.object(forKey: "hotkeyKeyCode") as? Int).map(UInt32.init) ?? UInt32(kVK_ANSI_2) }
        set { defaults.set(Int(newValue), forKey: "hotkeyKeyCode") }
    }

    static var hotkeyModifiers: UInt32 {
        get { (defaults.object(forKey: "hotkeyModifiers") as? Int).map(UInt32.init) ?? UInt32(cmdKey | shiftKey) }
        set { defaults.set(Int(newValue), forKey: "hotkeyModifiers") }
    }

    // Хоткей «копировать с переносами строк» (по умолчанию ⇧⌥S)
    static var lineBreaksKeyCode: UInt32 {
        get { (defaults.object(forKey: "lineBreaksKeyCode") as? Int).map(UInt32.init) ?? UInt32(kVK_ANSI_S) }
        set { defaults.set(Int(newValue), forKey: "lineBreaksKeyCode") }
    }

    static var lineBreaksModifiers: UInt32 {
        get { (defaults.object(forKey: "lineBreaksModifiers") as? Int).map(UInt32.init) ?? UInt32(optionKey | shiftKey) }
        set { defaults.set(Int(newValue), forKey: "lineBreaksModifiers") }
    }

    // Хоткей «распознать и перевести» (по умолчанию ⇧⌥T)
    static var translateKeyCode: UInt32 {
        get { (defaults.object(forKey: "translateKeyCode") as? Int).map(UInt32.init) ?? UInt32(kVK_ANSI_T) }
        set { defaults.set(Int(newValue), forKey: "translateKeyCode") }
    }

    static var translateModifiers: UInt32 {
        get { (defaults.object(forKey: "translateModifiers") as? Int).map(UInt32.init) ?? UInt32(optionKey | shiftKey) }
        set { defaults.set(Int(newValue), forKey: "translateModifiers") }
    }

    // Перевод: целевой язык (код BCP-47) и движок ("apple" | "google")
    static var translateTarget: String {
        get { defaults.string(forKey: "translateTarget") ?? "ru" }
        set { defaults.set(newValue, forKey: "translateTarget") }
    }

    static var translateEngine: String {
        get { defaults.string(forKey: "translateEngine") ?? "apple" }
        set { defaults.set(newValue, forKey: "translateEngine") }
    }
}

// MARK: - Автозапуск при входе в систему

enum Autostart {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Tomass: autostart error: \(error.localizedDescription)")
        }
    }
}

// MARK: - Человекочитаемое представление хоткея

private let keyChars: [UInt32: String] = {
    var map: [UInt32: String] = [:]
    let pairs: [(UInt32, String)] = [
        (UInt32(kVK_ANSI_A), "A"), (UInt32(kVK_ANSI_B), "B"), (UInt32(kVK_ANSI_C), "C"),
        (UInt32(kVK_ANSI_D), "D"), (UInt32(kVK_ANSI_E), "E"), (UInt32(kVK_ANSI_F), "F"),
        (UInt32(kVK_ANSI_G), "G"), (UInt32(kVK_ANSI_H), "H"), (UInt32(kVK_ANSI_I), "I"),
        (UInt32(kVK_ANSI_J), "J"), (UInt32(kVK_ANSI_K), "K"), (UInt32(kVK_ANSI_L), "L"),
        (UInt32(kVK_ANSI_M), "M"), (UInt32(kVK_ANSI_N), "N"), (UInt32(kVK_ANSI_O), "O"),
        (UInt32(kVK_ANSI_P), "P"), (UInt32(kVK_ANSI_Q), "Q"), (UInt32(kVK_ANSI_R), "R"),
        (UInt32(kVK_ANSI_S), "S"), (UInt32(kVK_ANSI_T), "T"), (UInt32(kVK_ANSI_U), "U"),
        (UInt32(kVK_ANSI_V), "V"), (UInt32(kVK_ANSI_W), "W"), (UInt32(kVK_ANSI_X), "X"),
        (UInt32(kVK_ANSI_Y), "Y"), (UInt32(kVK_ANSI_Z), "Z"),
        (UInt32(kVK_ANSI_0), "0"), (UInt32(kVK_ANSI_1), "1"), (UInt32(kVK_ANSI_2), "2"),
        (UInt32(kVK_ANSI_3), "3"), (UInt32(kVK_ANSI_4), "4"), (UInt32(kVK_ANSI_5), "5"),
        (UInt32(kVK_ANSI_6), "6"), (UInt32(kVK_ANSI_7), "7"), (UInt32(kVK_ANSI_8), "8"),
        (UInt32(kVK_ANSI_9), "9"),
        (UInt32(kVK_Space), "Space"), (UInt32(kVK_Return), "↩"), (UInt32(kVK_Tab), "⇥"),
        (UInt32(kVK_Delete), "⌫"), (UInt32(kVK_Escape), "Esc"),
        (UInt32(kVK_ANSI_Minus), "-"), (UInt32(kVK_ANSI_Equal), "="),
        (UInt32(kVK_ANSI_Comma), ","), (UInt32(kVK_ANSI_Period), "."),
        (UInt32(kVK_ANSI_Slash), "/"), (UInt32(kVK_ANSI_Semicolon), ";"),
        (UInt32(kVK_ANSI_Quote), "'"), (UInt32(kVK_ANSI_LeftBracket), "["),
        (UInt32(kVK_ANSI_RightBracket), "]"), (UInt32(kVK_ANSI_Backslash), "\\"),
        (UInt32(kVK_ANSI_Grave), "`"),
    ]
    for (code, char) in pairs { map[code] = char }
    return map
}()

func hotkeyString(keyCode: UInt32, modifiers: UInt32) -> String {
    var s = ""
    if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
    if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
    if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
    if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
    return s + (keyChars[keyCode] ?? "Key \(keyCode)")
}

func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
    var result: UInt32 = 0
    if flags.contains(.command) { result |= UInt32(cmdKey) }
    if flags.contains(.option) { result |= UInt32(optionKey) }
    if flags.contains(.shift) { result |= UInt32(shiftKey) }
    if flags.contains(.control) { result |= UInt32(controlKey) }
    return result
}

private func isModifierKeyCode(_ keyCode: UInt16) -> Bool {
    // 0x36–0x3F: правая ⌘, ⌘, ⇧, Caps, ⌥, ⌃ и их правые пары, Fn
    keyCode >= 0x36 && keyCode <= 0x3F
}

// MARK: - Поле записи хоткея

/// Универсальное поле записи комбинации: текущее значение читает через
/// readCombo, новую комбинацию отдаёт через onChange (куда и куда её
/// сохранить — решает владелец). Таких полей в настройках теперь три.
final class HotkeyField: NSView {
    var onChange: ((UInt32, UInt32) -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let readCombo: () -> (keyCode: UInt32, modifiers: UInt32)
    private var recording = false

    init(readCombo: @escaping () -> (keyCode: UInt32, modifiers: UInt32)) {
        self.readCombo = readCombo
        super.init(frame: NSRect(x: 0, y: 0, width: 150, height: 26))
        wantsLayer = true
        layer?.cornerRadius = 6
        label.alignment = .center
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        label.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
        widthAnchor.constraint(equalToConstant: 150).isActive = true
        heightAnchor.constraint(equalToConstant: 26).isActive = true
        updateLabel()
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        updateLabel()
        needsDisplay = true
        return true
    }

    override func mouseDown(with event: NSEvent) {
        recording = true
        window?.makeFirstResponder(self)
        label.stringValue = "Press shortcut…"
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { return }
        if event.keyCode == UInt16(kVK_Escape) {
            recording = false
            updateLabel()
            needsDisplay = true
            return
        }
        // Отдельные нажатия модификаторов игнорируем — ждём комбинацию
        if isModifierKeyCode(event.keyCode) { return }
        let modifiers = carbonModifiers(from: event.modifierFlags)
        guard modifiers != 0 else {
            NSSound.beep()
            label.stringValue = "Add ⌘/⌥/⌃/⇧"
            return
        }
        recording = false
        updateLabel()
        needsDisplay = true
        onChange?(UInt32(event.keyCode), modifiers)
    }

    override func draw(_ dirtyRect: NSRect) {
        let bg: NSColor
        let border: NSColor
        if recording {
            bg = NSColor.controlBackgroundColor
            border = NSColor.controlAccentColor
        } else {
            bg = NSColor.controlBackgroundColor
            border = NSColor.separatorColor
        }
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        bg.setFill()
        path.fill()
        border.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    func updateLabel() {
        let combo = readCombo()
        label.stringValue = hotkeyString(keyCode: combo.keyCode, modifiers: combo.modifiers)
    }
}

// MARK: - Окно настроек

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    /// Вызывается при смене любого из трёх хоткеев:
    /// первый аргумент — id функции (1 = копировать, 2 = переносы строк, 3 = перевести),
    /// AppDelegate перерегистрирует соответствующий Carbon-хоткей.
    var onHotkeyChange: ((UInt32, UInt32, UInt32) -> Void)?

    private var window: NSWindow?
    private var captureField: HotkeyField!
    private var lineBreaksField: HotkeyField!
    private var translateField: HotkeyField!
    private var autostartCheck: NSButton!
    private var permissionStatus: NSTextField!
    private var languagePopup: NSPopUpButton!
    private var enginePopup: NSPopUpButton!
    private var pollTimer: Timer?

    func show() {
        if window == nil { build() }
        refresh()
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        startPolling()
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 470),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Tomass Settings"
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.delegate = self

        // — Хоткеи (три функции, все настраиваемые)
        captureField = HotkeyField { (Settings.hotkeyKeyCode, Settings.hotkeyModifiers) }
        captureField.onChange = { [weak self] code, mods in self?.applyHotkey(1, code, mods) }
        let captureHint = NSTextField(wrappingLabelWithString:
            "Click the field, then press a key combination (Esc — cancel)")
        captureHint.font = NSFont.systemFont(ofSize: 11)
        captureHint.textColor = .secondaryLabelColor
        let captureColumn = NSStackView(views: [captureField, captureHint])
        captureColumn.orientation = .vertical
        captureColumn.alignment = .leading
        captureColumn.spacing = 4

        lineBreaksField = HotkeyField { (Settings.lineBreaksKeyCode, Settings.lineBreaksModifiers) }
        lineBreaksField.onChange = { [weak self] code, mods in self?.applyHotkey(2, code, mods) }

        translateField = HotkeyField { (Settings.translateKeyCode, Settings.translateModifiers) }
        translateField.onChange = { [weak self] code, mods in self?.applyHotkey(3, code, mods) }

        // — Автозапуск
        autostartCheck = NSButton(checkboxWithTitle: "Launch at Login",
                                  target: self, action: #selector(autostartToggled(_:)))

        let autostartHint = NSTextField(wrappingLabelWithString:
            "Tip: keep the app in a fixed location (e.g. /Applications) so this survives rebuilds")
        autostartHint.font = NSFont.systemFont(ofSize: 11)
        autostartHint.textColor = .secondaryLabelColor
        let autostartColumn = NSStackView(views: [autostartCheck, autostartHint])
        autostartColumn.orientation = .vertical
        autostartColumn.alignment = .leading
        autostartColumn.spacing = 4

        // — Перевод: целевой язык и движок
        languagePopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 190, height: 26), pullsDown: false)
        for entry in TranslateLanguages.list {
            languagePopup.addItem(withTitle: entry.name)
            languagePopup.lastItem?.representedObject = entry.code
        }
        languagePopup.target = self
        languagePopup.action = #selector(translateTargetChanged(_:))

        enginePopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 190, height: 26), pullsDown: false)
        enginePopup.addItem(withTitle: "Apple — offline (macOS 26+)")
        enginePopup.lastItem?.representedObject = "apple"
        enginePopup.addItem(withTitle: "Google — online")
        enginePopup.lastItem?.representedObject = "google"
        enginePopup.target = self
        enginePopup.action = #selector(translateEngineChanged(_:))

        let engineHint = NSTextField(wrappingLabelWithString:
            "Apple: offline, macOS 26+. Google: needs internet, works on macOS 14")
        engineHint.font = NSFont.systemFont(ofSize: 11)
        engineHint.textColor = .secondaryLabelColor
        let translateColumn = NSStackView(views: [languagePopup, enginePopup, engineHint])
        translateColumn.orientation = .vertical
        translateColumn.alignment = .leading
        translateColumn.spacing = 4

        // — Разрешения
        permissionStatus = NSTextField(labelWithString: "")
        permissionStatus.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let openPerms = NSButton(title: "Open System Settings…", target: self,
                                 action: #selector(openPermissions(_:)))
        openPerms.bezelStyle = .rounded
        let permsRow = NSStackView(views: [permissionStatus, openPerms])
        permsRow.spacing = 10

        let rows: [NSView] = [
            row("Capture (copy)", captureColumn),
            row("Keep Line Breaks", lineBreaksField),
            row("Translate", translateField),
            row("Autostart", autostartColumn),
            row("Translate to", translateColumn),
            row("Screen Recording", permsRow),
        ]

        let column = NSStackView(views: rows)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 18
        column.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        w.contentView = column
        w.setContentSize(NSSize(width: 460, height: 470))
        window = w
        refresh()
    }

    private func row(_ title: String, _ control: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let stack = NSStackView(views: [label, control])
        stack.spacing = 12
        return stack
    }

    private func refresh() {
        captureField.updateLabel()
        lineBreaksField.updateLabel()
        translateField.updateLabel()
        autostartCheck.state = Autostart.isEnabled ? .on : .off
        languagePopup.selectItem(at: TranslateLanguages.list.firstIndex(where: { $0.code == Settings.translateTarget }) ?? 0)
        enginePopup.selectItem(at: Settings.translateEngine == "google" ? 1 : 0)
        updatePermissionStatus()
    }

    /// Сохраняет новую комбинацию одной из трёх функций.
    /// Дубликаты запрещены: если комбинация уже занята другой функцией —
    /// сигналим и откатываем надпись (не сохраняя).
    private func applyHotkey(_ id: UInt32, _ keyCode: UInt32, _ modifiers: UInt32) {
        let current: [(UInt32, UInt32, UInt32)] = [
            (1, Settings.hotkeyKeyCode, Settings.hotkeyModifiers),
            (2, Settings.lineBreaksKeyCode, Settings.lineBreaksModifiers),
            (3, Settings.translateKeyCode, Settings.translateModifiers),
        ]
        if current.contains(where: { $0.0 != id && $0.1 == keyCode && $0.2 == modifiers }) {
            NSSound.beep()
            refresh() // откатить надпись к сохранённой комбинации
            return
        }
        switch id {
        case 1: Settings.hotkeyKeyCode = keyCode; Settings.hotkeyModifiers = modifiers
        case 2: Settings.lineBreaksKeyCode = keyCode; Settings.lineBreaksModifiers = modifiers
        case 3: Settings.translateKeyCode = keyCode; Settings.translateModifiers = modifiers
        default: break
        }
        onHotkeyChange?(id, keyCode, modifiers)
        refresh()
    }

    private func updatePermissionStatus() {
        let granted = CGPreflightScreenCaptureAccess()
        permissionStatus.stringValue = granted ? "Granted" : "Not granted"
        permissionStatus.textColor = granted ? NSColor.systemGreen : NSColor.systemRed
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    @objc private func autostartToggled(_ sender: NSButton) {
        Autostart.setEnabled(sender.state == .on)
        // Показываем фактическое состояние (register может не удаться)
        autostartCheck.state = Autostart.isEnabled ? .on : .off
    }

    @objc private func translateTargetChanged(_ sender: NSPopUpButton) {
        if let code = sender.selectedItem?.representedObject as? String {
            Settings.translateTarget = code
        }
    }

    @objc private func translateEngineChanged(_ sender: NSPopUpButton) {
        if let engine = sender.selectedItem?.representedObject as? String {
            Settings.translateEngine = engine
        }
    }

    @objc private func openPermissions(_ sender: NSButton) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        pollTimer?.invalidate()
        pollTimer = nil
        sender.orderOut(nil)
        return false
    }
}
