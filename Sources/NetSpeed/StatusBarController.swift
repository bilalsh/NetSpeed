// SPDX-License-Identifier: GPL-3.0-or-later
//
// Copyright (C) 2026 Neo
//
// This file is part of NetSpeed, distributed under the terms of the
// GNU General Public License version 3 or later. See LICENSE.

import AppKit
import Combine

@MainActor
final class StatusBarController {
    private let statusItem: NSStatusItem
    private let model: NetworkModel
    private let settings: AppSettings
    private let openSettings: () -> Void

    /// The entire status-item content — glyph plus one or two lines of
    /// text — is rendered as a single bitmap and shown in this image view.
    ///
    /// Earlier versions used a stack of `NSTextField`s and fought AppKit's
    /// auto-layout (intrinsic content size, stack spacing, baseline
    /// offsets) to get two lines to sit tightly and evenly. Drawing
    /// everything by hand into one `NSImage`, with explicit Y-coordinates
    /// for each line, sidesteps that entirely: there's no layout system to
    /// fight, just a few numbers to position text precisely.
    private let contentView = NSImageView()
    private var contentWidthConstraint: NSLayoutConstraint!

    private var cancellables = Set<AnyCancellable>()

    init(
        model: NetworkModel,
        settings: AppSettings,
        openSettings: @escaping () -> Void
    ) {
        self.model = model
        self.settings = settings
        self.openSettings = openSettings

        statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength
        )

        configureView()
        configureMenu()
        update()

        // Redraw when a new reading arrives or any preference changes.
        // `objectWillChange` fires *before* the value is set, so hop to the
        // next main-queue turn to read the settled values.
        model.$reading
            .sink { [weak self] _ in self?.scheduleUpdate() }
            .store(in: &cancellables)

        settings.objectWillChange
            .sink { [weak self] _ in self?.scheduleUpdate() }
            .store(in: &cancellables)
    }

    // MARK: - View

    private func configureView() {
        guard let button = statusItem.button else {
            return
        }

        contentView.imageScaling = .scaleNone
        contentView.translatesAutoresizingMaskIntoConstraints = false

        button.subviews.forEach { $0.removeFromSuperview() }
        button.addSubview(contentView)

        contentWidthConstraint = contentView.widthAnchor.constraint(equalToConstant: 1)

        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: button.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            contentWidthConstraint
        ])
    }

    private func configureMenu() {
        let menu = NSMenu()

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit NetSpeed",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func scheduleUpdate() {
        DispatchQueue.main.async { [weak self] in
            self?.update()
        }
    }

    func update() {
        let bothVisible = settings.showDownload && settings.showUpload

        let downloadText = format(arrow: "↓", value: model.reading.downloadBytesPerSecond)
        let uploadText = format(arrow: "↑", value: model.reading.uploadBytesPerSecond)

        let lines: [String]
        if bothVisible {
            lines = [downloadText, uploadText]
        } else if settings.showDownload {
            lines = [downloadText]
        } else {
            lines = [uploadText]
        }

        let image = Self.renderContent(lines: lines)

        contentView.image = image
        contentWidthConstraint.constant = image.size.width

        // The image is a template glyph with no semantic text, so VoiceOver
        // needs an explicit spoken description of the current reading.
        statusItem.button?.setAccessibilityLabel(accessibilityDescription(lines: lines))
    }

    /// Spoken words for the readout's one-letter units, so VoiceOver says
    /// "kilobytes" instead of reading a bare "K" as a letter.
    private static let spokenUnits: [String: String] = [
        "K": "kilobytes",
        "M": "megabytes",
        "G": "gigabytes",
        "T": "terabytes",
        "P": "petabytes",
    ]

    private func accessibilityDescription(lines: [String]) -> String {
        // The visual readout is deliberately terse ("↓ 12.7 K"); spell it
        // out for VoiceOver — which would read a bare unit as a letter —
        // and make the implicit per-second rate explicit:
        // "↓ 12.7 K" -> "Download 12.7 kilobytes per second"
        lines.map { line in
            let direction = line.hasPrefix("↓") ? "Download" : "Upload"
            let body = line.dropFirst(2) // skip the arrow and the space
            guard let space = body.firstIndex(of: " ") else {
                return "\(direction) \(body)" // "0" and "—" carry no unit
            }
            let magnitude = body[..<space]
            let unit = Self.spokenUnits[String(body[body.index(after: space)...])]
            return "\(direction) \(magnitude) \(unit.map { "\($0) per second" } ?? "per second")"
        }.joined(separator: ", ")
    }

    // MARK: - Rendering

    /// Fixed glyph canvas size and the gap between the glyph and the text
    /// that follows it.
    private static let glyphSize: CGFloat = 18
    private static let glyphTextGap: CGFloat = 4
    /// Menu-bar text sizes. Two stacked lines must stay small enough to fit
    /// the menu bar's height. The single line is a fixed 11 pt rather than
    /// the system menu-bar font (13 pt on macOS 27), which read too heavy
    /// next to the glyph — a tuned choice, not a guess.
    private static let twoLineFontSize: CGFloat = 9.5
    private static let oneLineFontSize: CGFloat = 11

    /// Horizontal compression applied to the readout text (see `drawLine`).
    /// Approximates a condensed typeface while keeping the monospaced-digit
    /// system font: real condensed faces either aren't reliably available on
    /// macOS or lose tabular digits, which would make the numbers jiggle as
    /// the reading ticks inside the fixed-width field.
    private static let textCondenseFactor: CGFloat = 0.85
    /// Breathing room before the glyph and after the text, so the content
    /// doesn't sit flush against the menu's highlight edge when the status
    /// item is active.
    private static let leadingPadding: CGFloat = 2
    private static let trailingPadding: CGFloat = 2

    /// Draws the glyph and one or two lines of text into a single bitmap,
    /// with explicit Y-coordinates for each line rather than relying on
    /// stack-view layout. The text field is a constant width (see
    /// `reservedTextWidth`) rather than hugging the current reading, so the
    /// status item's length never changes as the numbers tick.
    private static func renderContent(lines: [String]) -> NSImage {
        let fontSize: CGFloat = lines.count == 2 ? twoLineFontSize : oneLineFontSize
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]

        let condense = Self.textCondenseFactor
        let lineSizes = lines.map { ($0 as NSString).size(withAttributes: attributes) }
        // Lay the text out in a field of fixed width — the widest reading any
        // realistic speed produces — instead of fitting the current text, so
        // the status item's length (and the position of neighbouring menu-bar
        // icons) never changes as the numbers tick. The field only grows if a
        // reading somehow exceeds it, so nothing is ever clipped.
        let textWidth = max(
            Self.reservedTextWidth(attributes: attributes),
            (lineSizes.map(\.width).max() ?? 0) * condense
        )

        // A little vertical padding above/below so the glyph doesn't touch
        // the top/bottom edge of the status item's highlight when active.
        let verticalPadding: CGFloat = 3
        let contentHeight = max(glyphSize, lines.count == 2 ? fontSize * 2.1 : fontSize * 1.3)
        let imageHeight = contentHeight + verticalPadding * 2

        let imageWidth = leadingPadding + glyphSize + glyphTextGap + textWidth + trailingPadding
        let size = NSSize(width: ceil(imageWidth), height: ceil(imageHeight))

        let image = NSImage(size: size, flipped: false) { rect in
            let glyphY = (size.height - glyphSize) / 2
            drawGlyph(in: NSRect(x: leadingPadding, y: glyphY, width: glyphSize, height: glyphSize))

            let textX = leadingPadding + glyphSize + glyphTextGap

            if lines.count == 2 {
                // Two lines: split the available height in half and centre
                // each line's text within its half — explicit positions,
                // no stack-view spacing/intrinsic-size guesswork.
                let lineHeight = contentHeight / 2
                let topLineY = verticalPadding + lineHeight
                let bottomLineY = verticalPadding

                for (index, line) in lines.enumerated() {
                    let lineSize = lineSizes[index]
                    let boxY = index == 0 ? topLineY : bottomLineY
                    let y = boxY + (lineHeight - lineSize.height) / 2
                    drawLine(line, at: NSPoint(x: textX, y: y), condense: condense, attributes: attributes)
                }
            } else if let line = lines.first {
                let lineSize = lineSizes[0]
                let y = (size.height - lineSize.height) / 2
                drawLine(line, at: NSPoint(x: textX, y: y), condense: condense, attributes: attributes)
            }

            return true
        }

        image.isTemplate = true
        return image
    }

    /// Draws one readout line at `point`, horizontally compressed by
    /// `condense` (see `textCondenseFactor`). The scale is applied around
    /// the draw origin, so the text stays left-aligned at `point`.
    private static func drawLine(
        _ line: String,
        at point: NSPoint,
        condense: CGFloat,
        attributes: [NSAttributedString.Key: Any]
    ) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        let transform = NSAffineTransform()
        transform.translateX(by: point.x, yBy: point.y)
        transform.scaleX(by: condense, yBy: 1)
        transform.concat()

        (line as NSString).draw(at: .zero, withAttributes: attributes)
    }

    /// Width of the widest plausible reading, used as a constant text-field
    /// width so the status item's length never changes as the numbers tick
    /// (which would otherwise shove neighbouring menu-bar icons around).
    ///
    /// `SpeedFormatter` keeps the mantissa < 1000 (the [1000, 1024) band of
    /// any unit rounds up into the next, so a thousands separator never
    /// appears) and rounds mantissas at or above 100 to whole numbers. The
    /// widest shape is therefore a sub-100 "99.9" mantissa — three digits
    /// plus a decimal point narrower than a digit, so wider than a whole
    /// "999" — plus a one-letter unit (K/M/G/T/P are all one letter), e.g.
    /// "↓ 99.9 M"; measuring that for both arrows reserves enough for every
    /// speed a real connection produces. Absurd values past the largest
    /// unit are covered by the field-growing fallback in `renderContent`
    /// rather than being clipped.
    private static func reservedTextWidth(
        attributes: [NSAttributedString.Key: Any]
    ) -> CGFloat {
        let templates = [
            "↓ 99.9 M",
            "↑ 99.9 M",
        ]
        return ceil(
            templates
                .map { ($0 as NSString).size(withAttributes: attributes).width }
                .max() ?? 0
        ) * Self.textCondenseFactor
    }

    /// Draws the monochrome "N" glyph into `rect`, using the *exact* path
    /// data from the real app icon (`app-icon.svg`) — not a simplified
    /// approximation — so the menu-bar glyph is guaranteed to match it.
    /// Quadratic curves from the original SVG are converted to the cubic
    /// curves `NSBezierPath` supports (`CP1 = p0 + 2/3*(q-p0)`,
    /// `CP2 = p1 + 2/3*(q-p1)`, the standard quadratic-to-cubic formula).
    ///
    /// The glyph paths in `app-icon.svg` are authored in a 556x514, y-down
    /// local space — the SVG wraps them in `translate(261.8 280.7)
    /// scale(0.9)` to center the artwork on its 1024x1024 tile, but the
    /// coordinates used here are the raw 556x514 ones. `NSImage(flipped:
    /// false)` draws y-up, so fitting the artwork into the 18x18 canvas
    /// means scaling it down and flipping y: `scale(0.03)` keeps both
    /// dimensions inside 18pt (0.03x556 = 16.68 wide, 0.03x514 = 15.42
    /// tall), and `translate(0.7, 16.6)` with a negative y-scale centers
    /// the flipped result. Verified against the path's first point
    /// (100, 8), which should land near the top of the canvas: NS y =
    /// 16.6 - 0.03x8 = 16.36 of 18.
    ///
    /// `rect` is expected to be 18x18 (`glyphSize`); this additionally
    /// scales by `rect.width / 18` so the glyph still fits if that ever
    /// changes.
    private static func drawGlyph(in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        let designSize: CGFloat = 18
        let outerScale = rect.width / designSize

        let outer = NSAffineTransform()
        outer.translateX(by: rect.minX, yBy: rect.minY)
        outer.scale(by: outerScale)
        outer.concat()

        // translate(0.7, 16.6) + scale(0.03, -0.03), applied second so it
        // acts on the original 556x514 path coordinates.
        let iconTransform = NSAffineTransform()
        iconTransform.translateX(by: 0.7, yBy: 16.6)
        iconTransform.scaleX(by: 0.03, yBy: -0.03)
        iconTransform.concat()

        NSColor.black.setFill()

        let upPath = NSBezierPath()
        upPath.move(to: NSPoint(x: 100, y: 8))
        upPath.curve(to: NSPoint(x: 136.0000, y: 14.0000), controlPoint1: NSPoint(x: 112.0000, y: 2.6667), controlPoint2: NSPoint(x: 124.0000, y: 4.6667))
        upPath.line(to: NSPoint(x: 228, y: 124))
        upPath.curve(to: NSPoint(x: 226.0000, y: 154.0000), controlPoint1: NSPoint(x: 234.6667, y: 134.6667), controlPoint2: NSPoint(x: 234.0000, y: 144.6667))
        upPath.curve(to: NSPoint(x: 204.0000, y: 162.0000), controlPoint1: NSPoint(x: 220.6667, y: 159.3333), controlPoint2: NSPoint(x: 213.3333, y: 162.0000))
        upPath.line(to: NSPoint(x: 158, y: 162))
        upPath.line(to: NSPoint(x: 158, y: 480))
        upPath.curve(to: NSPoint(x: 118.0000, y: 508.0000), controlPoint1: NSPoint(x: 158.0000, y: 498.6667), controlPoint2: NSPoint(x: 144.6667, y: 508.0000))
        upPath.curve(to: NSPoint(x: 78.0000, y: 480.0000), controlPoint1: NSPoint(x: 91.3333, y: 508.0000), controlPoint2: NSPoint(x: 78.0000, y: 498.6667))
        upPath.line(to: NSPoint(x: 78, y: 162))
        upPath.line(to: NSPoint(x: 34, y: 162))
        upPath.curve(to: NSPoint(x: 4.0000, y: 146.0000), controlPoint1: NSPoint(x: 18.0000, y: 162.0000), controlPoint2: NSPoint(x: 8.0000, y: 156.6667))
        upPath.curve(to: NSPoint(x: 12.0000, y: 120.0000), controlPoint1: NSPoint(x: 1.3333, y: 136.6667), controlPoint2: NSPoint(x: 4.0000, y: 128.0000))
        upPath.line(to: NSPoint(x: 98, y: 10))
        upPath.close()
        upPath.fill()

        let connectorPath = NSBezierPath()
        connectorPath.move(to: NSPoint(x: 178, y: 182))
        connectorPath.line(to: NSPoint(x: 210, y: 182))
        connectorPath.curve(to: NSPoint(x: 246.0000, y: 158.0000), controlPoint1: NSPoint(x: 224.6667, y: 179.3333), controlPoint2: NSPoint(x: 236.6667, y: 171.3333))
        connectorPath.line(to: NSPoint(x: 252, y: 154))
        connectorPath.line(to: NSPoint(x: 380, y: 328))
        connectorPath.line(to: NSPoint(x: 338, y: 330))
        connectorPath.curve(to: NSPoint(x: 308.0000, y: 352.0000), controlPoint1: NSPoint(x: 327.3333, y: 334.0000), controlPoint2: NSPoint(x: 317.3333, y: 341.3333))
        connectorPath.close()
        connectorPath.fill()

        let downPath = NSBezierPath()
        downPath.move(to: NSPoint(x: 402, y: 30))
        downPath.curve(to: NSPoint(x: 440.0000, y: 4.0000), controlPoint1: NSPoint(x: 402.0000, y: 12.6667), controlPoint2: NSPoint(x: 414.6667, y: 4.0000))
        downPath.curve(to: NSPoint(x: 478.0000, y: 30.0000), controlPoint1: NSPoint(x: 465.3333, y: 4.0000), controlPoint2: NSPoint(x: 478.0000, y: 12.6667))
        downPath.line(to: NSPoint(x: 478, y: 346))
        downPath.line(to: NSPoint(x: 522, y: 346))
        downPath.curve(to: NSPoint(x: 552.0000, y: 364.0000), controlPoint1: NSPoint(x: 538.0000, y: 347.3333), controlPoint2: NSPoint(x: 548.0000, y: 353.3333))
        downPath.curve(to: NSPoint(x: 544.0000, y: 390.0000), controlPoint1: NSPoint(x: 554.6667, y: 373.3333), controlPoint2: NSPoint(x: 552.0000, y: 382.0000))
        downPath.line(to: NSPoint(x: 462, y: 492))
        downPath.curve(to: NSPoint(x: 420.0000, y: 498.0000), controlPoint1: NSPoint(x: 450.0000, y: 506.6667), controlPoint2: NSPoint(x: 436.0000, y: 508.6667))
        downPath.line(to: NSPoint(x: 336, y: 396))
        downPath.curve(to: NSPoint(x: 326.0000, y: 364.0000), controlPoint1: NSPoint(x: 324.0000, y: 384.0000), controlPoint2: NSPoint(x: 320.6667, y: 373.3333))
        downPath.curve(to: NSPoint(x: 352.0000, y: 346.0000), controlPoint1: NSPoint(x: 330.0000, y: 353.3333), controlPoint2: NSPoint(x: 338.6667, y: 347.3333))
        downPath.line(to: NSPoint(x: 402, y: 346))
        downPath.close()
        downPath.fill()
    }

    // MARK: - Formatting

    private func format(arrow: String, value: Double?) -> String {
        guard let value else {
            return "\(arrow) —"
        }

        guard value > 0 else {
            return "\(arrow) 0"
        }

        // No "/s" suffix: the sampler ticks every second, so every reading
        // is implicitly a per-second rate — dropping the suffix keeps the
        // readout (and its reserved width) tight.
        return "\(arrow) \(SpeedFormatter.rate(value))"
    }

    // MARK: - Actions

    @objc
    private func showSettings() {
        openSettings()
    }

    @objc
    private func quit() {
        NSApplication.shared.terminate(nil)
    }
}