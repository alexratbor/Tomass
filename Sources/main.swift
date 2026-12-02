import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller = TextCaptureController.shared
    private let hotKeys = HotKeyManager.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        registerHotKeys()
        SettingsWindowController.shared.onHotkeyChange = { [weak self] id, keyCode, modifiers in
            self?.reRegisterHotkey(id: id)
        }
        // Инициализируем настройки заранее на главном потоке
        _ = Settings.hudDuration
        // Сразу проверяем разрешение записи экрана; если нет — панель с кнопкой
        // в настройки и авто-детект выдачи (без перезапуска).
        PermissionGuide.shared.checkOnLaunch()
    }

    private func setupMenu() {
        let menu = NSMenu()

        let shortcut = hotkeyString(keyCode: Settings.hotkeyKeyCode,
                                    modifiers: Settings.hotkeyModifiers)
        let lineBreaksShortcut = hotkeyString(keyCode: Settings.lineBreaksKeyCode,
                                              modifiers: Settings.lineBreaksModifiers)
        let translateShortcut = hotkeyString(keyCode: Settings.translateKeyCode,
                                             modifiers: Settings.translateModifiers)

        let capture = NSMenuItem(title: "Capture Text (\(shortcut))",
                                 action: #selector(captureTextAction), keyEquivalent: "")
        capture.target = self
        menu.addItem(capture)

        let captureLines = NSMenuItem(title: "Capture Text — Keep Line Breaks (\(lineBreaksShortcut))",
                                      action: #selector(captureTextKeepLines), keyEquivalent: "")
        captureLines.target = self
        menu.addItem(captureLines)

        let captureTranslate = NSMenuItem(title: "Capture Text & Translate (\(translateShortcut))",
                                          action: #selector(captureAndTranslate), keyEquivalent: "")
        captureTranslate.target = self
        menu.addItem(captureTranslate)

        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.keyEquivalentModifierMask = .command
        settings.target = self
        menu.addItem(settings)

        let about = NSMenuItem(title: "About Tomass", action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        menu.addItem(.separator())

        // terminate: живёт на NSApplication — target оставляем nil (responder chain),
        // иначе выход не срабатывает.
        menu.addItem(withTitle: "Quit Tomass", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        statusItem.menu = menu
        if let button = statusItem.button {
            // Иконка строки меню — котёнок-шаблон (монохромная, адаптируется к тёмному/светлому меню)
            if let url = Bundle.main.url(forResource: "kitten_menubar", withExtension: "png"),
               let kitten = NSImage(contentsOf: url) {
                kitten.size = NSSize(width: 20, height: 15) // пропорции 256×189
                kitten.isTemplate = true
                button.image = kitten
            } else if let url = Bundle.main.url(forResource: "tomass_logo", withExtension: "png"),
                      let logo = NSImage(contentsOf: url) {
                logo.size = NSSize(width: 18, height: 18)
                logo.isTemplate = false
                button.image = logo
            } else if let icon = NSImage(systemSymbolName: "cat", accessibilityDescription: "Tomass") {
                button.image = icon
            } else {
                button.title = "😺"
            }
            button.toolTip = "Tomass — grab text from the screen"
        }
    }

    private func registerHotKeys() {
        // Основной хоткей (настраиваемый): одна строка через пробелы
        registerCaptureHotkey()
        // Хоткей «переносы строк» (настраиваемый, по умолчанию ⇧⌥S)
        hotKeys.register(keyCode: Settings.lineBreaksKeyCode,
                         modifiers: Settings.lineBreaksModifiers, id: 2) { [weak self] in
            self?.controller.captureText(preserveLineBreaks: true)
        }
        // Хоткей «перевести» (настраиваемый, по умолчанию ⇧⌥T)
        hotKeys.register(keyCode: Settings.translateKeyCode,
                         modifiers: Settings.translateModifiers, id: 3) { [weak self] in
            self?.controller.captureAndTranslate()
        }
    }

    private func registerCaptureHotkey() {
        hotKeys.register(keyCode: Settings.hotkeyKeyCode,
                         modifiers: Settings.hotkeyModifiers, id: 1) { [weak self] in
            self?.controller.captureText(preserveLineBreaks: false)
        }
    }

    /// Смена любого хоткея из настроек: перерегистрируем только его и обновляем меню
    private func reRegisterHotkey(id: UInt32) {
        hotKeys.unregister(id: id)
        switch id {
        case 1:
            registerCaptureHotkey()
        case 2:
            hotKeys.register(keyCode: Settings.lineBreaksKeyCode,
                             modifiers: Settings.lineBreaksModifiers, id: 2) { [weak self] in
                self?.controller.captureText(preserveLineBreaks: true)
            }
        case 3:
            hotKeys.register(keyCode: Settings.translateKeyCode,
                             modifiers: Settings.translateModifiers, id: 3) { [weak self] in
                self?.controller.captureAndTranslate()
            }
        default:
            break
        }
        setupMenu()
    }

    @objc private func captureTextAction() { controller.captureText(preserveLineBreaks: false) }

    @objc private func captureTextKeepLines() { controller.captureText(preserveLineBreaks: true) }

    @objc private func captureAndTranslate() { controller.captureAndTranslate() }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func openAbout() {
        AboutPanelController.shared.show()
    }

    @objc private func openScreenCaptureSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated {
    AppDelegate()
}
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
