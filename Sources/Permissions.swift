import AppKit

/// Проверка разрешений при запуске: единственное, что нужно Tomass —
/// «Запись экрана» (хоткеи через Carbon разрешений не требуют).
/// Если разрешения нет — показываем панель с кнопкой в настройки и раз в 2 секунды
/// проверяем; как только пользователь выдал — сами прогреваем движок и объявляем готовность.
@MainActor
final class PermissionGuide {
    static let shared = PermissionGuide()

    private var panel: NSPanel?
    private var timer: Timer?

    func checkOnLaunch() {
        // Прогрев OCR запускаем сразу — он не требует разрешения экрана
        // (SCShareableContent внутри просто завершится ошибкой, не страшно).
        Warmup.start()
        if CGPreflightScreenCaptureAccess() {
            return
        }
        // Просим систему сразу показать нативный запрос разрешения
        CGRequestScreenCaptureAccess()
        showPanel()
    }

    private func showPanel() {
        let title = NSTextField(labelWithString: "Screen Recording permission needed")
        title.font = NSFont.systemFont(ofSize: 15, weight: .semibold)

        let body = NSTextField(wrappingLabelWithString:
            "Tomass grabs text from your screen, so macOS requires the Screen Recording permission.\n\nEnable Tomass in System Settings → Privacy & Security → Screen Recording. Tomass will detect it automatically — no restart needed.")
        body.font = NSFont.systemFont(ofSize: 12.5)

        let open = NSButton(title: "Open System Settings", target: self, action: #selector(openSettings(_:)))
        open.bezelStyle = .rounded
        open.keyEquivalent = "\r"

        let later = NSButton(title: "Later", target: self, action: #selector(closePanel(_:)))
        later.bezelStyle = .rounded

        let buttons = NSStackView(views: [open, later])
        buttons.spacing = 10

        let column = NSStackView(views: [title, body, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 12
        column.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)

        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 190),
                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
        p.title = "Tomass"
        p.isReleasedWhenClosed = false
        p.level = .floating
        p.contentView = column
        p.center()
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        panel = p

        startPolling()
    }

    private func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            Task { @MainActor in
                guard let self else { t.invalidate(); return }
                if CGPreflightScreenCaptureAccess() {
                    t.invalidate()
                    self.timer = nil
                    self.panel?.orderOut(nil)
                    self.panel = nil
                    // Прогреваемся сразу, чтобы первый захват был быстрым
                    Warmup.start()
                    Hud.shared.show("Tomass is ready!", success: true)
                }
            }
        }
    }

    @objc private func openSettings(_ sender: NSButton) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func closePanel(_ sender: NSButton) {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
    }
}
