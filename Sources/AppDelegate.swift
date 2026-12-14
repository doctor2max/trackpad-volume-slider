import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let hudWindow = VolumeHUDWindow()
    private var visualizerController: TrackpadVisualizerWindowController?

    private let launchAgentLabel = "com.max.trackpadvolumeslider"
    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupManager()
        let devices = TrackpadManager.shared.startMonitoring()
        updateStatusIcon()

        if devices <= 0 {
            let alert = NSAlert()
            alert.messageText = "لم يتم العثور على تراك باد"
            alert.informativeText = "تأكد من تشغيل البرنامج على جهاز MacBook أو توصيل Apple Magic Trackpad."
            alert.runModal()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        TrackpadManager.shared.stopMonitoring()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func setupManager() {
        let manager = TrackpadManager.shared

        manager.onVolumeChanged = { [weak self] volume, muted in
            guard let self = self else { return }
            if manager.showHUD {
                self.hudWindow.show(volume: volume, muted: muted)
            }
            self.updateStatusIcon(volume: volume, muted: muted)
        }

        manager.onStateChanged = { [weak self] in
            self?.updateStatusIcon()
            self?.visualizerController?.syncFromManager()
        }
    }

    private func updateStatusIcon(volume: Float? = nil, muted: Bool? = nil) {
        guard let button = statusItem?.button else { return }
        let enabled = TrackpadManager.shared.isEnabled

        let symbolName: String
        if !enabled {
            symbolName = "speaker.slash"
        } else {
            let isMuted = muted ?? VolumeController.shared.isMuted()
            let vol = volume ?? VolumeController.shared.getVolume()
            if isMuted || vol <= 0.005 {
                symbolName = "speaker.slash.fill"
            } else if vol < 0.35 {
                symbolName = "speaker.wave.1.fill"
            } else if vol < 0.7 {
                symbolName = "speaker.wave.2.fill"
            } else {
                symbolName = "speaker.wave.3.fill"
            }
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Trackpad Volume Slider")
        image?.isTemplate = true
        button.image = image
        button.alphaValue = enabled ? 1.0 : 0.45
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let manager = TrackpadManager.shared

        // Header status
        let statusText = manager.isEnabled
            ? "شريط الصوت العلوي: مفعّل (\(Int(round(manager.stripHeight * 100)))%)"
            : "شريط الصوت العلوي: متوقف مؤقتاً"
        let headerItem = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let devText = manager.connectedDeviceCount > 0
            ? "التراك باد المتصل: \(manager.connectedDeviceCount)"
            : "لا يوجد تراك باد متصل"
        let devItem = NSMenuItem(title: devText, action: nil, keyEquivalent: "")
        devItem.isEnabled = false
        menu.addItem(devItem)

        menu.addItem(.separator())

        // Enable/Disable toggle
        let toggleItem = NSMenuItem(
            title: manager.isEnabled ? "إيقاف مؤقت" : "تفعيل",
            action: #selector(toggleEnabled),
            keyEquivalent: "e"
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        // Open Live Visualizer
        let vizItem = NSMenuItem(
            title: "معاينة وضبط الشريط العلوي...",
            action: #selector(openVisualizer),
            keyEquivalent: "p"
        )
        vizItem.target = self
        menu.addItem(vizItem)

        menu.addItem(.separator())

        // Strip Thickness Submenu
        let stripMenu = NSMenu()
        let stripPresets: [(String, Float)] = [
            ("رفيع جداً (8%)", 0.08),
            ("رفيع — افتراضي (12%)", 0.12),
            ("متوسط (16%)", 0.16),
            ("عريض (20%)", 0.20)
        ]
        for (title, value) in stripPresets {
            let item = NSMenuItem(title: title, action: #selector(selectStripHeight(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = abs(manager.stripHeight - value) < 0.01 ? .on : .off
            stripMenu.addItem(item)
        }
        let stripParent = NSMenuItem(title: "سماكة الشريط العلوي", action: nil, keyEquivalent: "")
        stripParent.submenu = stripMenu
        menu.addItem(stripParent)

        // Sensitivity Submenu
        let sensMenu = NSMenu()
        let sensPresets: [(String, Float)] = [
            ("دقيقة / بطيئة (0.75x)", 0.75),
            ("متوازنة — افتراضي (1.15x)", 1.15),
            ("سريعة (1.60x)", 1.60)
        ]
        for (title, value) in sensPresets {
            let item = NSMenuItem(title: title, action: #selector(selectSensitivity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = abs(manager.sensitivity - value) < 0.05 ? .on : .off
            sensMenu.addItem(item)
        }
        let sensParent = NSMenuItem(title: "حساسية السحب", action: nil, keyEquivalent: "")
        sensParent.submenu = sensMenu
        menu.addItem(sensParent)

        menu.addItem(.separator())

        // Show Floating HUD
        let hudItem = NSMenuItem(title: "إظهار شريط الصوت العائم (HUD)", action: #selector(toggleHUD), keyEquivalent: "")
        hudItem.target = self
        hudItem.state = manager.showHUD ? .on : .off
        menu.addItem(hudItem)

        // Freeze Cursor while sliding
        let freezeTitle = manager.isAccessibilityTrusted(prompt: false)
            ? "تجميد المؤشر أثناء السحب"
            : "تجميد المؤشر أثناء السحب (يتطلب إذن إمكانية الوصول)"
        let freezeItem = NSMenuItem(title: freezeTitle, action: #selector(toggleFreezeCursor), keyEquivalent: "")
        freezeItem.target = self
        freezeItem.state = (manager.freezeCursor && manager.isAccessibilityTrusted(prompt: false)) ? .on : .off
        menu.addItem(freezeItem)

        // Invert direction
        let invertItem = NSMenuItem(title: "عكس اتجاه السحب (يسار يرفع، يمين يخفض)", action: #selector(toggleInvert), keyEquivalent: "")
        invertItem.target = self
        invertItem.state = manager.invertDirection ? .on : .off
        menu.addItem(invertItem)

        menu.addItem(.separator())

        // Launch at login
        let loginItem = NSMenuItem(title: "تشغيل تلقائي مع بدء النظام", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = isLaunchAtLoginEnabled() ? .on : .off
        menu.addItem(loginItem)

        // Restart sensor (helpful if external Magic Trackpad reconnected)
        let restartItem = NSMenuItem(title: "إعادة الاتصال بالتراك باد", action: #selector(restartSensor), keyEquivalent: "r")
        restartItem.target = self
        menu.addItem(restartItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "إنهاء", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Actions

    @objc private func toggleEnabled() {
        TrackpadManager.shared.isEnabled.toggle()
    }

    @objc private func openVisualizer() {
        if visualizerController == nil {
            visualizerController = TrackpadVisualizerWindowController()
        }
        visualizerController?.syncFromManager()
        TrackpadManager.shared.onTouchesUpdated = { [weak self] touches, isSliding in
            guard let self = self, let win = self.visualizerController?.window, win.isVisible else { return }
            self.visualizerController?.updateTouches(touches, isSliding: isSliding)
        }
        visualizerController?.showWindow(nil)
        visualizerController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func selectStripHeight(_ sender: NSMenuItem) {
        if let val = sender.representedObject as? Float {
            TrackpadManager.shared.stripHeight = val
        }
    }

    @objc private func selectSensitivity(_ sender: NSMenuItem) {
        if let val = sender.representedObject as? Float {
            TrackpadManager.shared.sensitivity = val
        }
    }

    @objc private func toggleHUD() {
        TrackpadManager.shared.showHUD.toggle()
    }

    @objc private func toggleFreezeCursor() {
        let manager = TrackpadManager.shared
        if !manager.freezeCursor {
            let trusted = manager.isAccessibilityTrusted(prompt: true)
            manager.freezeCursor = true
            if !trusted {
                let alert = NSAlert()
                alert.messageText = "إذن إمكانية الوصول مطلوب لتجميد المؤشر"
                alert.informativeText = "البرنامج يعمل للتحكم بالصوت مباشرة بدون هذا الإذن، لكن لتجميد مؤشر الماوس أثناء السحب على الشريط العلوي، فعّل البرنامج من:\nSystem Settings → Privacy & Security → Accessibility"
                alert.runModal()
            }
        } else {
            manager.freezeCursor = false
        }
    }

    @objc private func toggleInvert() {
        TrackpadManager.shared.invertDirection.toggle()
    }

    @objc private func restartSensor() {
        TrackpadManager.shared.restartMonitoring()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Launch at Login (LaunchAgent)

    private func isLaunchAtLoginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    @objc private func toggleLaunchAtLogin() {
        if isLaunchAtLoginEnabled() {
            try? FileManager.default.removeItem(at: launchAgentURL)
        } else {
            guard let execPath = Bundle.main.executablePath else { return }
            let dir = launchAgentURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let plist: [String: Any] = [
                "Label": launchAgentLabel,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: launchAgentURL)
            }
        }
    }
}
