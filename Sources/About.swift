import AppKit

/// Окно «About Tomass»: логотип, версия, описание, текущий хоткей.
@MainActor
final class AboutPanelController {
    static let shared = AboutPanelController()

    private var panel: NSPanel?
    private var hotkeyLabel: NSTextField?

    func show() {
        if panel == nil { build() }
        let shortcut = hotkeyString(keyCode: Settings.hotkeyKeyCode,
                                    modifiers: Settings.hotkeyModifiers)
        hotkeyLabel?.stringValue = "Hotkey: \(shortcut) (change in Settings…)"
        panel?.center()
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300),
                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
        p.title = "About Tomass"
        p.isReleasedWhenClosed = false
        p.level = .floating

        // Логотип приложения
        let logo = NSImageView()
        logo.imageFrameStyle = .none
        if let url = Bundle.main.url(forResource: "tomass_logo", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: 96, height: 96)
            logo.image = image
        }
        logo.setContentHuggingPriority(.required, for: .vertical)

        let title = NSTextField(labelWithString: "Tomass")
        title.font = NSFont.systemFont(ofSize: 21, weight: .bold)
        title.alignment = .center

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let versionLabel = NSTextField(labelWithString: "Version \(version)")
        versionLabel.font = NSFont.systemFont(ofSize: 12)
        versionLabel.textColor = .secondaryLabelColor
        versionLabel.alignment = .center

        let tagline = NSTextField(wrappingLabelWithString:
            "Grab text from your screen — select any area and it lands in your clipboard as a single line.")
        tagline.font = NSFont.systemFont(ofSize: 12.5)
        tagline.alignment = .center
        tagline.setContentHuggingPriority(.defaultLow, for: .vertical)

        let shortcut = hotkeyString(keyCode: Settings.hotkeyKeyCode,
                                    modifiers: Settings.hotkeyModifiers)
        let hotkeyLabel = NSTextField(labelWithString: "Hotkey: \(shortcut) (change in Settings…)")
        hotkeyLabel.font = NSFont.systemFont(ofSize: 11.5)
        hotkeyLabel.textColor = .secondaryLabelColor
        hotkeyLabel.alignment = .center
        self.hotkeyLabel = hotkeyLabel

        let copyright = NSTextField(labelWithString: "© 2026 Tomass")
        copyright.font = NSFont.systemFont(ofSize: 11)
        copyright.textColor = .tertiaryLabelColor
        copyright.alignment = .center

        let column = NSStackView(views: [logo, title, versionLabel, tagline, hotkeyLabel, copyright])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = 10
        column.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 16, right: 20)

        p.contentView = column
        panel = p
    }
}
