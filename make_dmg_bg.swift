// Рисует фоновую картинку для окна установщика DMG (1600×960 = окно 800×480 @2x).
// Тёмный градиент, две «посадочные зоны» с иконками и стрелка между ними.
import AppKit

let scale: CGFloat = 2.0
let size = NSSize(width: 800 * scale, height: 480 * scale)

let image = NSImage(size: size)
image.lockFocus()

guard let ctx = NSGraphicsContext.current?.cgContext else { fatalError("no ctx") }

// 1. Фоновый вертикальный градиент
let colors = [
    NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.16, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.10, alpha: 1).cgColor,
] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.55, 1.0])!
ctx.drawLinearGradient(gradient,
                       start: CGPoint(x: 0, y: 0),
                       end: CGPoint(x: 0, y: size.height),
                       options: [])

// 2. Мягкое свечение в верхней части (ламповый тон, чтобы фон был «живой»)
ctx.saveGState()
ctx.clip(to: CGRect(origin: .zero, size: size))
let glowGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [
                                NSColor(calibratedWhite: 1, alpha: 0.06).cgColor,
                                NSColor(calibratedWhite: 1, alpha: 0.0).cgColor,
                              ] as CFArray,
                              locations: [0, 1])!
ctx.drawRadialGradient(glowGradient,
                       startCenter: CGPoint(x: size.width * 0.5, y: size.height * 1.35),
                       startRadius: 0,
                       endCenter: CGPoint(x: size.width * 0.5, y: size.height * 1.35),
                       endRadius: size.height * 1.1,
                       options: [.drawsAfterEndLocation])
ctx.restoreGState()

enum IconSide { case left, right }
func drawDropZone(at point: NSPoint, label: String, dashed: Bool, iconSide: IconSide) {
    let radius: CGFloat = 88 * scale
    let rect = NSRect(x: point.x - radius, y: point.y - radius,
                      width: radius * 2, height: radius * 2)
    let path = CGPath(roundedRect: rect, cornerWidth: 20 * scale, cornerHeight: 20 * scale, transform: nil)
    // Лёгкая заливка зоны
    ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.045).cgColor)
    ctx.addPath(path)
    ctx.fillPath()
    // Пунктирная обводка (тон, как в приложении)
    if dashed {
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.10).cgColor)
        ctx.setLineWidth(1.5 * scale)
        ctx.setLineDash(phase: 0, lengths: [6 * scale, 5 * scale])
        ctx.addPath(path)
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
    }
    // Текст подложки
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13 * scale, weight: .medium),
        .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.35),
    ]
    let text = label as NSString
    let ts = text.size(withAttributes: attrs)
    text.draw(at: NSPoint(x: point.x - ts.width / 2, y: point.y - radius - 30 * scale), withAttributes: attrs)
}

drawDropZone(at: NSPoint(x: 190 * scale, y: 220 * scale), label: "Tomass", dashed: true, iconSide: .left)
drawDropZone(at: NSPoint(x: 610 * scale, y: 220 * scale), label: "Applications", dashed: true, iconSide: .right)

// 3. Стрелка между зонами (PNG-стрелка будет поверх иконок приложения, а тут — мягкая подсказка)
let arrowColor = NSColor(calibratedWhite: 1, alpha: 0.15)
let arrowAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 34 * scale, weight: .light),
    .foregroundColor: arrowColor,
]
let arrow = "→" as NSString
let asz = arrow.size(withAttributes: arrowAttrs)
arrow.draw(at: NSPoint(x: size.width / 2 - asz.width / 2, y: 220 * scale - asz.height / 2), withAttributes: arrowAttrs)

// 4. Подпись внизу по центру
let hint = "Drag Tomass into Applications to install"
let hintAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12 * scale, weight: .regular),
    .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.28),
]
let hintSize = (hint as NSString).size(withAttributes: hintAttrs)
(hint as NSString).draw(at: NSPoint(x: size.width / 2 - hintSize.width / 2, y: 34 * scale), withAttributes: hintAttrs)

image.unlockFocus()

// Сохраняем PNG
guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
else { fatalError("png fail") }

let out = FileManager.default.currentDirectoryPath + "/dmg_background.png"
let url = URL(fileURLWithPath: out)
try? FileManager.default.removeItem(at: url)
try! png.write(to: url)
print("OK: \(out) (\(Int(size.width))x\(Int(size.height)))")
