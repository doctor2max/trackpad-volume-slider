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

        manager.onHUDUpdate = { [weak self] display in
            guard let self = self else { return }
            if manager.showHUD {
                self.hudWindow.show(display)
            }
            if case .volume(let v, let m) = display {
                self.updateStatusIcon(volume: v, muted: m)
            }
        }

        manager.onStateChanged = { [weak self] in
            self?.updateStatusIcon()
            self?.visualizerController?.syncFromManager()
        }

        HotKeyManager.shared.onHotKeyPressed = { [weak self] in
            guard let self = self else { return }
            manager.isEnabled.toggle()
            if manager.showHUD {
                self.hudWindow.show(.statusToast(enabled: manager.isEnabled))
            }
        }
    }

    private func updateStatusIcon(volume: Float? = nil, muted: Bool? = nil) {
        guard let button = statusItem?.button else { return }
        let manager = TrackpadManager.shared
        let enabled = manager.isEnabled

        let symbolName: String
        if !enabled {
            symbolName = "pause.circle"
        } else {
            switch manager.slideMode {
            case .volume:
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
            case .brightness:
                symbolName = "sun.max.fill"
            case .timeline:
                symbolName = "timeline.selection"
            }
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Trackpad Volume Slider")
            ?? NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "Trackpad Volume Slider")
        image?.isTemplate = true
        button.image = image
        button.alphaValue = enabled ? 1.0 : 0.45
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let manager = TrackpadManager.shared

        let fingerDesc = (manager.requiredFingers == 2) ? "إصبعين" : "إصبع واحد"
        let statusText = manager.isEnabled
            ? "مفعّل: \(manager.slideMode.shortArabic) • \(fingerDesc) • \(Int(round(manager.stripHeight * 100)))%"
            : "شريط التراك باد: متوقف مؤقتاً"
        let headerItem = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let devText = manager.connectedDeviceCount > 0
            ? "التراك باد المتصل: \(manager.connectedDeviceCount)"
            : "لا يوجد تراك باد متصل"
        let devItem = NSMenuItem(title: devText, action: nil, keyEquivalent: "")
        devItem.isEnabled = false
        menu.addItem(devItem)

        if manager.slideMode == .timeline && !manager.isAccessibilityTrusted(prompt: false) {
            let warnItem = NSMenuItem(
                title: "⚠️ فعّل إذن إمكانية الوصول ليعمل التايملاين",
                action: #selector(promptAccessibilityForTimeline),
                keyEquivalent: ""
            )
            warnItem.target = self
            menu.addItem(warnItem)
        }

        menu.addItem(.separator())

        // Enable / Pause toggle (showing active global shortcut)
        let hkSuffix = manager.hotKeyPreset.shortLabel.isEmpty ? "" : " (\(manager.hotKeyPreset.shortLabel))"
        let toggleItem = NSMenuItem(
            title: (manager.isEnabled ? "إيقاف مؤقت" : "تفعيل") + hkSuffix,
            action: #selector(toggleEnabled),
            keyEquivalent: ""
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

        // Slide Mode Submenu (Volume / Brightness / Timeline)
        let modeMenu = NSMenu()
        for mode in SlideMode.allCases {
            let item = NSMenuItem(title: mode.arabicTitle, action: #selector(selectSlideMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (manager.slideMode == mode) ? .on : .off
            modeMenu.addItem(item)
        }
        let modeParent = NSMenuItem(title: "وظيفة الشريط العلوي (\(manager.slideMode.shortArabic))", action: nil, keyEquivalent: "")
        modeParent.submenu = modeMenu
        menu.addItem(modeParent)

        // Finger Count Submenu (2 Fingers default vs 1 Finger)
        let fingerMenu = NSMenu()
        let fingerOptions: [(String, Int)] = [
            ("إصبعين — افتراضي لمنع الأخطاء (2 Fingers)", 2),
            ("إصبع واحد (1 Finger)", 1)
        ]
        for (title, count) in fingerOptions {
            let item = NSMenuItem(title: title, action: #selector(selectFingerCount(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = count
            item.state = (manager.requiredFingers == count) ? .on : .off
            fingerMenu.addItem(item)
        }
        let fingerParent = NSMenuItem(title: "عدد الأصابع (\(fingerDesc))", action: nil, keyEquivalent: "")
        fingerParent.submenu = fingerMenu
        menu.addItem(fingerParent)

        // Global Toggle Shortcut Submenu
        let hkMenu = NSMenu()
        for preset in HotKeyPreset.allCases {
            let item = NSMenuItem(title: preset.displayTitle, action: #selector(selectHotKey(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = (manager.hotKeyPreset == preset) ? .on : .off
            hkMenu.addItem(item)
        }
        let hkParent = NSMenuItem(title: "اختصار التشغيل والإيقاف", action: nil, keyEquivalent: "")
        hkParent.submenu = hkMenu
        menu.addItem(hkParent)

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
        let hudItem = NSMenuItem(title: "إظهار الشريط العائم (HUD)", action: #selector(toggleHUD), keyEquivalent: "")
        hudItem.target = self
        hudItem.state = manager.showHUD ? .on : .off
        menu.addItem(hudItem)

        // Freeze Cursor & Scroll while sliding
        let freezeTitle = manager.isAccessibilityTrusted(prompt: false)
            ? "تجميد المؤشر والتمرير أثناء السحب"
            : "تجميد المؤشر والتمرير (يتطلب إذن إمكانية الوصول)"
        let freezeItem = NSMenuItem(title: freezeTitle, action: #selector(toggleFreezeCursor), keyEquivalent: "")
        freezeItem.target = self
        freezeItem.state = (manager.freezeCursor && manager.isAccessibilityTrusted(prompt: false)) ? .on : .off
        menu.addItem(freezeItem)

        // Invert direction
        let invertItem = NSMenuItem(title: "عكس اتجاه السحب", action: #selector(toggleInvert), keyEquivalent: "")
        invertItem.target = self
        invertItem.state = manager.invertDirection ? .on : .off
        menu.addItem(invertItem)

        menu.addItem(.separator())

        // Launch at login
        let loginItem = NSMenuItem(title: "تشغيل تلقائي مع بدء النظام", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = isLaunchAtLoginEnabled() ? .on : .off
        menu.addItem(loginItem)

        // Restart sensor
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
        if TrackpadManager.shared.showHUD {
            hudWindow.show(.statusToast(enabled: TrackpadManager.shared.isEnabled))
        }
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

    @objc private func selectSlideMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = SlideMode(rawValue: raw) {
            TrackpadManager.shared.slideMode = mode
            if mode == .timeline && !TrackpadManager.shared.isAccessibilityTrusted(prompt: true) {
                promptAccessibilityForTimeline()
            }
        }
    }

    @objc private func promptAccessibilityForTimeline() {
        _ = TrackpadManager.shared.isAccessibilityTrusted(prompt: true)
        let alert = NSAlert()
        alert.messageText = "إذن إمكانية الوصول مطلوب لوضع التايملاين"
        alert.informativeText = "لتقديم وترجيع الفيديوهات والتايملاين عبر أسهم لوحة المفاتيح، فعّل البرنامج من:\nSystem Settings → Privacy & Security → Accessibility\n\nملاحظة: إذا كان البرنامج مضافاً مسبقاً بعد التحديث، أزل التفعيل وأعد تشغيله أو احذفه (-) وأضفه من جديد."
        alert.runModal()
    }

    @objc private func selectFingerCount(_ sender: NSMenuItem) {
        if let count = sender.representedObject as? Int {
            TrackpadManager.shared.requiredFingers = count
        }
    }

    @objc private func selectHotKey(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let preset = HotKeyPreset(rawValue: raw) {
            TrackpadManager.shared.hotKeyPreset = preset
        }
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
                alert.messageText = "إذن إمكانية الوصول مطلوب لتجميد المؤشر والتمرير"
                alert.informativeText = "لتجميد مؤشر الماوس ومنع التمرير الأفقي أثناء السحب على الشريط العلوي، فعّل البرنامج من:\nSystem Settings → Privacy & Security → Accessibility"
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
