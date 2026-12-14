import Cocoa

final class VolumeHUDWindow: NSPanel {
    private let iconView = NSImageView()
    private let barTrack = NSView()
    private let barFill = NSView()
    private let percentLabel = NSTextField(labelWithString: "50%")
    private var barFillWidthConstraint: NSLayoutConstraint?
    private var hideTimer: Timer?

    init() {
        let width: CGFloat = 250
        let height: CGFloat = 52
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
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

        setupUI(width: width, height: height)
    }

    private func setupUI(width: CGFloat, height: CGFloat) {
        let effectView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = height / 2.0
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 0.75
        effectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        contentView = effectView

        // Speaker icon
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        iconView.contentTintColor = .labelColor
        effectView.addSubview(iconView)

        // Bar track
        barTrack.translatesAutoresizingMaskIntoConstraints = false
        barTrack.wantsLayer = true
        barTrack.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
        barTrack.layer?.cornerRadius = 4
        effectView.addSubview(barTrack)

        // Bar fill
        barFill.translatesAutoresizingMaskIntoConstraints = false
        barFill.wantsLayer = true
        barFill.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 1.0).cgColor
        barFill.layer?.cornerRadius = 4
        barTrack.addSubview(barFill)

        // Percentage label
        percentLabel.translatesAutoresizingMaskIntoConstraints = false
        percentLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        percentLabel.textColor = .labelColor
        percentLabel.alignment = .right
        effectView.addSubview(percentLabel)

        let widthConstraint = barFill.widthAnchor.constraint(equalToConstant: 0)
        self.barFillWidthConstraint = widthConstraint

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 16),
            iconView.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),

            percentLabel.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -16),
            percentLabel.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            percentLabel.widthAnchor.constraint(equalToConstant: 40),

            barTrack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            barTrack.trailingAnchor.constraint(equalTo: percentLabel.leadingAnchor, constant: -10),
            barTrack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            barTrack.heightAnchor.constraint(equalToConstant: 8),

            barFill.leadingAnchor.constraint(equalTo: barTrack.leadingAnchor),
            barFill.topAnchor.constraint(equalTo: barTrack.topAnchor),
            barFill.bottomAnchor.constraint(equalTo: barTrack.bottomAnchor),
            widthConstraint
        ])
    }

    func show(volume: Float, muted: Bool) {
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
        iconView.contentTintColor = (muted || pct == 0)
            ? NSColor.secondaryLabelColor
            : NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 1.0)

        percentLabel.stringValue = "\(pct)%"

        let trackWidth: CGFloat = 250 - 16 - 22 - 10 - 10 - 40 - 16 // 136pt
        barFillWidthConstraint?.constant = trackWidth * CGFloat(muted ? 0 : clamped)
        barFill.layer?.backgroundColor = (muted || pct == 0)
            ? NSColor.secondaryLabelColor.cgColor
            : NSColor(calibratedRed: 0.08, green: 0.74, blue: 0.86, alpha: 1.0).cgColor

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
