# Trackpad Volume Slider

**Control macOS volume, screen brightness, or timeline scrubbing by sliding along the thin top strip of your MacBook trackpad — zero lag, zero accidental triggers.**

![Trackpad Volume Slider Hero](assets/hero-banner.png)

## Why Trackpad Volume Slider?

Reaching for function keys or clicking the menu bar breaks your flow. **Trackpad Volume Slider** turns only the **thin top edge (default: top 12%)** of your MacBook Force Touch trackpad (or Apple Magic Trackpad) into an ultra-responsive horizontal slider — while keeping the remaining **88%** of the trackpad 100% untouched for normal cursor movement, scrolling, and gestures.

## What's New in v1.1.0

- **2-Finger Slide (New Default) + 1-Finger Option**: Requires **2 fingers** inside the top strip by default to eliminate accidental single-finger touches, with an instant toggle between **2 Fingers** and **1 Finger** in the Menu Bar or Live Visualizer.
- **Selectable Slide Mode**: Switch the top strip on the fly between **Volume**, **Screen Brightness**, and **Timeline Scrubbing** (left/right arrow scrubbing for video editors, YouTube, and media players).
- **Global Enable/Pause Shortcut**: Press **`⌥⌘V`** (customizable to `⌃⌥V`, `⌃⌥Space`, `⌥⌘S`, or disabled) from any app to pause or resume the slider, with a quick HUD toast confirmation.

## Key Features

- **Thin Top-Strip Only (`6%–25%`, default `12%`)**: Only activates when your finger(s) land directly inside the top strip and slide horizontally.
- **2-Finger or 1-Finger Mode**: Default 2-finger centroid tracking prevents accidental triggers, while 1-finger mode remains one click away.
- **3 Control Modes**: Control **System Volume** (`CoreAudio`), **Screen Brightness** (`DisplayServices`), or **Timeline Scrubbing** (`CGEvent` arrow keys).
- **Global Hotkey (`⌥⌘V`)**: Pause or resume anytime using Carbon `RegisterEventHotKey` — works globally without Accessibility permission.
- **Anti-Wander & Gesture Guard**: Normal cursor movement or scrolling starting from the bottom or middle of the trackpad that drifts into the top edge is completely ignored, as are vertical swipes.
- **Zero-Latency Engine**: Uses non-blocking coalesced async queues with position-anchored math — updates smoothly at trackpad speed and **stops the instant your fingers stop** (zero frame backlog, zero drift).
- **Translucent Floating macOS HUD**: Displays a minimal frosted-glass HUD pill at the top of the screen for volume, brightness, timeline direction, and hotkey pause/resume status.
- **Live Trackpad Visualizer**: Built-in real-time visual preview window with live mode & finger-count selectors, top strip thickness slider, and sensitivity slider.
- **Optional Cursor & Scroll Freeze**: Suppresses cursor movement and scroll-wheel events while actively sliding in the top strip (optional, via macOS Accessibility permission).
- **Zero External Dependencies**: Pure native Swift + C (`MultitouchSupport.framework`, `CoreAudio`, `DisplayServices`, `Carbon`, `Cocoa`).

## Interface & Live Visualizer

![App Interface and Live Visualizer](assets/app-interface.png)

## How It Works

![Smart Gesture Guard Diagram](assets/how-it-works.png)

1. **Top Strip Activation**: When your finger(s) land inside `y >= 1.0 - stripHeight` and move horizontally (`|dx| > |dy| * 1.15`), the slider engages.
2. **Position-Anchored Control**: Volume and brightness are computed directly from the horizontal offset from the landing anchor (`anchorValue + dx * sensitivity`), ensuring instant stops and zero drift.
3. **Auto-Mute / Auto-Unmute**: In Volume mode, sliding down to `0%` cleanly mutes output; sliding right from muted automatically unmutes and raises volume.

## Build from Source

Requires macOS 13.0+ (Apple Silicon) with Xcode Command Line Tools (`xcode-select --install`).

```bash
chmod +x build.sh
./build.sh
open TrackpadVolumeSlider.app
```

> **Tip:** Drag `TrackpadVolumeSlider.app` into `/Applications` and enable **Launch at Login** from the Menu Bar icon.

## Permissions

- **Volume, Brightness & Global Shortcut**: Work immediately out of the box — **no Accessibility permission required**.
- **Timeline Scrubbing & Cursor/Scroll Freeze *(Optional)***: macOS will prompt you to grant Accessibility access (`System Settings -> Privacy & Security -> Accessibility`) only when you enable *Timeline Scrubbing* mode or *Freeze Cursor & Scroll While Sliding*.

## Architecture

| File | Responsibility |
| :--- | :--- |
| `Sources/MultitouchBridge.h` & `.c` | Dynamically loads `MultitouchSupport.framework` (`dlopen`), maps the 64-bit `MTTouch` struct (96 bytes), and streams normalized `(x, y)` coordinates. |
| `Sources/TrackpadManager.swift` | Lock-protected gesture state machine (`.idle` -> `.armed` -> `.sliding`), 1/2-finger centroid tracking, anti-wander protection, wake-from-sleep recovery, and optional `CGEventTap` cursor/scroll freeze. |
| `Sources/VolumeController.swift` | Non-blocking coalesced `CoreAudio` volume & mute controller (`VirtualMainVolume` with automatic per-channel fallback). |
| `Sources/BrightnessController.swift` | Non-blocking coalesced `DisplayServices` screen brightness controller via `dlopen`. |
| `Sources/TimelineController.swift` | Injects Left/Right Arrow key events (`CGEvent`) for smooth timeline scrubbing in video editors and media players. |
| `Sources/HotKeyManager.swift` | Carbon `RegisterEventHotKey` global shortcut manager (`⌥⌘V` default) for instant enable/pause toggling. |
| `Sources/VolumeHUDWindow.swift` | Non-activating translucent `NSPanel` HUD capsule for volume, brightness, timeline, and hotkey status toasts. |
| `Sources/TrackpadVisualizer.swift` | Interactive real-time trackpad canvas with mode/finger-count controls, strip thickness, and sensitivity sliders. |
| `Sources/AppDelegate.swift` | Menu Bar (`NSStatusItem`) UI, mode/finger/shortcut submenus, UserDefaults persistence, and `LaunchAgents` login item toggle. |

## نظرة سريعة بالعربية (الإصدار 1.1)

**Trackpad Volume Slider** هو تطبيق macOS خفيف وأصلي (Swift + C) يتيح لك التحكم بالصوت أو إضاءة الشاشة أو شريط التايملاين بمجرد السحب يميناً أو يساراً على **الشريط العلوي الرفيع فقط** من التراك باد (افتراضياً أعلى **12%**)، بينما يبقى باقي التراك باد يعمل بشكل طبيعي تماماً.

- **السحب بإصبعين (افتراضي) أو بإصبع واحد:** لتفادي أي لمسات عشوائية، مع إمكانية التبديل بضغطة واحدة من الإعدادات.
- **3 أوضاع للتحكم:** التحكم في **مستوى الصوت**، أو **سطوع الشاشة**، أو **شريط التايملاين (Timeline)** لتقديم وترجيع الفيديوهات.
- **اختصار تشغيل وإيقاف عالمي (`⌥⌘V`):** إيقاف أو تفعيل التطبيق من داخل أي برنامج مع إشعار فوري على الشاشة.
- **حماية ذكية ضد اللمسات العشوائية + معاينة حية للتراك باد + شريط عائم (HUD) + تشغيل تلقائي مع النظام.**

## License

MIT License — Copyright (c) 2026 Mousa Owaynah (Dr. Max). See [LICENSE](LICENSE) for details.
