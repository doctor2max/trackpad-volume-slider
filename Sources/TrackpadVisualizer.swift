import Cocoa

final class TrackpadCanvasView: NSView {
    var touches: [TouchPointInfo] = [] {
        didSet { needsDisplay = true }
    }
    var isSliding: Bool = false {
        didSet { needsDisplay = true }
    }
    var stripHeight: Float = 0.12 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let padRect = bounds.insetBy(dx: 14, dy: 10)
        let padPath = NSBezierPath(roundedRect: padRect, xRadius: 16, yRadius: 16)

        // Trackpad base
        NSColor.controlBackgroundColor.setFill()
        padPath.fill()

        // Clip to trackpad interior for top strip
        NSGraphicsContext.saveGraphicsState()
        padPath.addClip()

        let stripPixelHeight = padRect.height * CGFloat(stripHeight)
        let stripRect = NSRect(
            x: padRect.minX,
            y: padRect.maxY - stripPixelHeight,
            width: padRect.width,
            height: stripPixelHeight
        )

        let stripColor = isSliding
            ? NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 0.34)
            : NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 0.18)
        stripColor.setFill()
        NSBezierPath(rect: stripRect).fill()

        // Dashed divider line at bottom of top strip
        let linePath = NSBezierPath()
        linePath.move(to: NSPoint(x: padRect.minX, y: stripRect.minY))
        linePath.line(to: NSPoint(x: padRect.maxX, y: stripRect.minY))
        linePath.lineWidth = 1.5
        let dash: [CGFloat] = [5, 4]
        linePath.setLineDash(dash, count: 2, phase: 0)
        NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 0.85).setStroke()
        linePath.stroke()

        // Strip label
        let stripText = "منطقة الصوت العلوية (\(Int(round(stripHeight * 100)))%)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(calibratedRed: 0.05, green: 0.58, blue: 0.70, alpha: 1.0)
        ]
        let textSize = stripText.size(withAttributes: attrs)
        let textPoint = NSPoint(
            x: padRect.midX - textSize.width / 2.0,
            y: max(stripRect.minY + 3, stripRect.midY - textSize.height / 2.0)
        )
        stripText.draw(at: textPoint, withAttributes: attrs)

        // Inactive area hint
        let hintText = "باقي التراك باد يعمل بشكل طبيعي" as NSString
        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        let hintSize = hintText.size(withAttributes: hintAttrs)
        hintText.draw(
            at: NSPoint(x: padRect.midX - hintSize.width / 2.0, y: padRect.minY + (padRect.height - stripPixelHeight) * 0.45),
            withAttributes: hintAttrs
        )

        // Draw live finger dots
        for t in touches {
            let cx = padRect.minX + CGFloat(t.x) * padRect.width
            let cy = padRect.minY + CGFloat(t.y) * padRect.height
            let r: CGFloat = t.isControllingVolume ? 11 : 8
            let dotRect = NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)

            if t.isControllingVolume {
                let glowRect = dotRect.insetBy(dx: -5, dy: -5)
                NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 0.28).setFill()
                NSBezierPath(ovalIn: glowRect).fill()
                NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 1.0).setFill()
            } else {
                NSColor.secondaryLabelColor.withAlphaComponent(0.65).setFill()
            }
            NSBezierPath(ovalIn: dotRect).fill()
        }

        NSGraphicsContext.restoreGraphicsState()

        // Trackpad outer border
        NSColor.separatorColor.setStroke()
        padPath.lineWidth = 1.5
        padPath.stroke()
    }
}

final class TrackpadVisualizerWindowController: NSWindowController {
    private let canvasView = TrackpadCanvasView()
    private let stripSlider = NSSlider(value: 12, minValue: 6, maxValue: 25, target: nil, action: nil)
    private let stripValueLabel = NSTextField(labelWithString: "12%")
    private let sensSlider = NSSlider(value: 1.15, minValue: 0.5, maxValue: 2.2, target: nil, action: nil)
    private let sensValueLabel = NSTextField(labelWithString: "1.15x")

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "معاينة التراك باد وضبط الشريط العلوي"
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        setupUI()
        syncFromManager()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        canvasView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(canvasView)

        let stripTitle = NSTextField(labelWithString: "سماكة الشريط العلوي:")
        stripTitle.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        stripTitle.translatesAutoresizingMaskIntoConstraints = false

        stripSlider.translatesAutoresizingMaskIntoConstraints = false
        stripSlider.target = self
        stripSlider.action = #selector(stripSliderChanged)

        stripValueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        stripValueLabel.alignment = .right
        stripValueLabel.translatesAutoresizingMaskIntoConstraints = false

        let sensTitle = NSTextField(labelWithString: "حساسية السحب:")
        sensTitle.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        sensTitle.translatesAutoresizingMaskIntoConstraints = false

        sensSlider.translatesAutoresizingMaskIntoConstraints = false
        sensSlider.target = self
        sensSlider.action = #selector(sensSliderChanged)

        sensValueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        sensValueLabel.alignment = .right
        sensValueLabel.translatesAutoresizingMaskIntoConstraints = false

        let noteLabel = NSTextField(labelWithString: "ضع إصبعاً واحداً في الشريط العلوي واسحب يميناً لرفع الصوت أو يساراً لخفضه.")
        noteLabel.font = NSFont.systemFont(ofSize: 11.5)
        noteLabel.textColor = .secondaryLabelColor
        noteLabel.alignment = .center
        noteLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stripTitle)
        contentView.addSubview(stripSlider)
        contentView.addSubview(stripValueLabel)
        contentView.addSubview(sensTitle)
        contentView.addSubview(sensSlider)
        contentView.addSubview(sensValueLabel)
        contentView.addSubview(noteLabel)

        NSLayoutConstraint.activate([
            canvasView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            canvasView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            canvasView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            canvasView.heightAnchor.constraint(equalToConstant: 215),

            stripTitle.topAnchor.constraint(equalTo: canvasView.bottomAnchor, constant: 14),
            stripTitle.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            stripTitle.widthAnchor.constraint(equalToConstant: 125),

            stripValueLabel.centerYAnchor.constraint(equalTo: stripTitle.centerYAnchor),
            stripValueLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            stripValueLabel.widthAnchor.constraint(equalToConstant: 44),

            stripSlider.centerYAnchor.constraint(equalTo: stripTitle.centerYAnchor),
            stripSlider.leadingAnchor.constraint(equalTo: stripTitle.trailingAnchor, constant: 8),
            stripSlider.trailingAnchor.constraint(equalTo: stripValueLabel.leadingAnchor, constant: -8),

            sensTitle.topAnchor.constraint(equalTo: stripTitle.bottomAnchor, constant: 14),
            sensTitle.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            sensTitle.widthAnchor.constraint(equalToConstant: 125),

            sensValueLabel.centerYAnchor.constraint(equalTo: sensTitle.centerYAnchor),
            sensValueLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            sensValueLabel.widthAnchor.constraint(equalToConstant: 44),

            sensSlider.centerYAnchor.constraint(equalTo: sensTitle.centerYAnchor),
            sensSlider.leadingAnchor.constraint(equalTo: sensTitle.trailingAnchor, constant: 8),
            sensSlider.trailingAnchor.constraint(equalTo: sensValueLabel.leadingAnchor, constant: -8),

            noteLabel.topAnchor.constraint(equalTo: sensTitle.bottomAnchor, constant: 16),
            noteLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            noteLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18)
        ])
    }

    func syncFromManager() {
        let h = TrackpadManager.shared.stripHeight
        let s = TrackpadManager.shared.sensitivity
        canvasView.stripHeight = h
        stripSlider.doubleValue = Double(h * 100.0)
        stripValueLabel.stringValue = "\(Int(round(h * 100)))%"
        sensSlider.doubleValue = Double(s)
        sensValueLabel.stringValue = String(format: "%.2fx", s)
    }

    func updateTouches(_ touches: [TouchPointInfo], isSliding: Bool) {
        canvasView.touches = touches
        canvasView.isSliding = isSliding
    }

    @objc private func stripSliderChanged() {
        let pct = Float(round(stripSlider.doubleValue))
        let fraction = pct / 100.0
        TrackpadManager.shared.stripHeight = fraction
        canvasView.stripHeight = fraction
        stripValueLabel.stringValue = "\(Int(pct))%"
    }

    @objc private func sensSliderChanged() {
        let val = Float(sensSlider.doubleValue)
        TrackpadManager.shared.sensitivity = val
        sensValueLabel.stringValue = String(format: "%.2fx", val)
    }
}
