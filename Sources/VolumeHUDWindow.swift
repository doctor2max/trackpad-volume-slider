import Cocoa

enum HUDDisplayState {
    case volume(Float, muted: Bool)
    case brightness(Float)
    case timeline(forward: Bool, stepCount: Int)
    case statusToast(enabled: Bool)
    case permissionRequired(String)
}

final class VolumeHUDWindow: NSPanel {
    private let iconView = NSImageView()
    private let barTrack = NSView()
    private let barFill = NSView()
    private let valueLabel = NSTextField(labelWithString: "50%")
    private let toastLabel = NSTextField(labelWithString: "")
    private var barFillWidthConstraint: NSLayoutConstraint?
    private var hideTimer: Timer?

    private let panelWidth: CGFloat = 276
    private let panelHeight: CGFloat = 54

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 276, height: 54),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        alphaValue = 0.0

        setupUI()
    }

    private func setupUI() {
        let effectView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight))
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = panelHeight / 2.0
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 0.75
        effectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        contentView = effectView

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        iconView.contentTintColor = .labelColor
        effectView.addSubview(iconView)

        barTrack.translatesAutoresizingMaskIntoConstraints = false
        barTrack.wantsLayer = true
        barTrack.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
        barTrack.layer?.cornerRadius = 4
        effectView.addSubview(barTrack)

        barFill.translatesAutoresizingMaskIntoConstraints = false
        barFill.wantsLayer = true
        barFill.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 1.0).cgColor
        barFill.layer?.cornerRadius = 4
        barTrack.addSubview(barFill)

        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        valueLabel.textColor = .labelColor
        valueLabel.alignment = .right
        effectView.addSubview(valueLabel)

        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        toastLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        toastLabel.textColor = .labelColor
        toastLabel.alignment = .center
        toastLabel.isHidden = true
        effectView.addSubview(toastLabel)

        let widthConstraint = barFill.widthAnchor.constraint(equalToConstant: 0)
        self.barFillWidthConstraint = widthConstraint

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 16),
            iconView.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),

            valueLabel.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -16),
            valueLabel.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            valueLabel.widthAnchor.constraint(equalToConstant: 44),

            barTrack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            barTrack.trailingAnchor.constraint(equalTo: valueLabel.leadingAnchor, constant: -10),
            barTrack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            barTrack.heightAnchor.constraint(equalToConstant: 8),

            barFill.leadingAnchor.constraint(equalTo: barTrack.leadingAnchor),
            barFill.topAnchor.constraint(equalTo: barTrack.topAnchor),
            barFill.bottomAnchor.constraint(equalTo: barTrack.bottomAnchor),
            widthConstraint,

            toastLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            toastLabel.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -16),
            toastLabel.centerYAnchor.constraint(equalTo: effectView.centerYAnchor)
        ])
    }

    func show(_ display: HUDDisplayState) {
        let trackWidth: CGFloat = panelWidth - 16 - 24 - 10 - 10 - 44 - 16 // 156pt
        let aqua = NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 1.0)
        let amber = NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.16, alpha: 1.0)
        let emerald = NSColor(calibratedRed: 0.16, green: 0.84, blue: 0.54, alpha: 1.0)

        switch display {
        case .volume(let volume, let muted):
            barTrack.isHidden = false
            valueLabel.isHidden = false
            toastLabel.isHidden = true

            let clamped = max(0.0, min(1.0, volume))
            let pct = muted ? 0 : Int(round(clamped * 100))
            let symbolName: String
            if muted || pct == 0 {
                symbolName = "speaker.slash.fill"
            } else if pct < 34 {
                symbolName = "speaker.wave.1.fill"
            } else if pct < 67 {
                symbolName = "speaker.wave.2.fill"
            } else {
                symbolName = "speaker.wave.3.fill"
            }

            iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            iconView.contentTintColor = (muted || pct == 0) ? .secondaryLabelColor : aqua
            valueLabel.stringValue = "\(pct)%"
            barFillWidthConstraint?.constant = trackWidth * CGFloat(muted ? 0 : clamped)
            barFill.layer?.backgroundColor = ((muted || pct == 0) ? NSColor.secondaryLabelColor : aqua).cgColor

        case .brightness(let level):
            barTrack.isHidden = false
            valueLabel.isHidden = false
            toastLabel.isHidden = true

            let clamped = max(0.0, min(1.0, level))
            let pct = Int(round(clamped * 100))
            let symbolName = pct < 45 ? "sun.min.fill" : "sun.max.fill"

            iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            iconView.contentTintColor = amber
            valueLabel.stringValue = "\(pct)%"
            barFillWidthConstraint?.constant = trackWidth * CGFloat(clamped)
            barFill.layer?.backgroundColor = amber.cgColor

        case .timeline(let forward, let stepCount):
            barTrack.isHidden = true
            valueLabel.isHidden = true
            toastLabel.isHidden = false

            let symbolName = forward ? "forward.fill" : "backward.fill"
            iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            iconView.contentTintColor = emerald
            toastLabel.stringValue = forward ? "تقديم التايملاين (+\(stepCount))" : "ترجيع التايملاين (-\(stepCount))"

        case .statusToast(let enabled):
            barTrack.isHidden = true
            valueLabel.isHidden = true
            toastLabel.isHidden = false

            iconView.image = NSImage(
                systemSymbolName: enabled ? "checkmark.circle.fill" : "pause.circle.fill",
                accessibilityDescription: nil
            )
            iconView.contentTintColor = enabled ? aqua : .secondaryLabelColor
            toastLabel.stringValue = enabled ? "شريط التراك باد: مفعّل" : "شريط التراك باد: متوقف مؤقتاً"

        case .permissionRequired(let message):
            barTrack.isHidden = true
            valueLabel.isHidden = true
            toastLabel.isHidden = false

            iconView.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            iconView.contentTintColor = amber
            toastLabel.stringValue = message
        }

        positionOnMainScreen()

        if !isVisible || alphaValue < 0.99 {
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                self.animator().alphaValue = 1.0
            }
        }

        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 0.95, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.28
                self.animator().alphaValue = 0.0
            }, completionHandler: {
                if self.alphaValue <= 0.01 {
                    self.orderOut(nil)
                }
            })
        }
    }

    private func positionOnMainScreen() {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visibleFrame = screen?.visibleFrame else { return }
        let x = visibleFrame.midX - frame.width / 2.0
        let y = visibleFrame.maxY - frame.height - 20.0
        setFrameOrigin(NSPoint(x: round(x), y: round(y)))
    }
}
