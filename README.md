# Trackpad Volume Slider

**Control macOS system volume by sliding one finger along the thin top strip of your MacBook trackpad — zero lag, zero accidental triggers.**

![Trackpad Volume Slider Hero](assets/hero-banner.png)

## Why Trackpad Volume Slider?

Reaching for function keys or clicking the menu bar breaks your flow. **Trackpad Volume Slider** turns only the **thin top edge (default: top 12%)** of your MacBook Force Touch trackpad (or Apple Magic Trackpad) into an ultra-responsive horizontal volume slider — while keeping the remaining **88%** of the trackpad 100% untouched for normal cursor movement, scrolling, and gestures.

## Key Features

- **Thin Top-Strip Only (`6%–25%`, default `12%`)**: Only activates when a single finger lands directly inside the top strip and slides horizontally.
- **Anti-Wander & Gesture Guard**: Normal cursor movement starting from the bottom or middle of the trackpad that drifts into the top edge is completely ignored, as are vertical swipes and multi-finger gestures.
- **Zero-Latency CoreAudio Engine**: Uses `CoreAudio` directly on an asynchronous coalesced audio queue with position-anchored math — volume updates smoothly at trackpad speed and **stops the instant your finger stops** (zero frame backlog, zero drift).
- **Translucent Floating macOS HUD**: Displays a minimal frosted-glass volume pill (`0%–100%`) at the top of the screen while sliding, auto-fading out smoothly.
- **Live Trackpad Visualizer**: Built-in real-time visual preview window showing your live finger position on the trackpad so you can fine-tune top strip thickness and slide sensitivity on the fly.
- **Optional Cursor Freeze**: Freeze the mouse cursor while actively sliding in the top strip (optional, via macOS Accessibility permission).
- **Lightweight Menu Bar App**: Runs quietly in the Menu Bar (`LSUIElement`) with Launch at Login support and automatic wake-from-sleep reconnection.
- **Zero External Dependencies**: Pure native Swift + C (`MultitouchSupport.framework`, `CoreAudio`, `Cocoa`).

## Interface & Live Visualizer

![App Interface and Live Visualizer](assets/app-interface.png)

## How It Works

![Smart Gesture Guard Diagram](assets/how-it-works.png)

1. **Top Strip Activation**: When a single new touch lands inside `y >= 1.0 - stripHeight` and moves horizontally (`|dx| > |dy| * 1.15`), the slider engages.
2. **Position-Anchored Volume**: Volume is computed directly from the finger's horizontal offset from its landing anchor (`anchorVolume + dx * sensitivity`), ensuring instant stops and zero drift.
3. **Auto-Mute / Auto-Unmute**: Sliding down to `0%` cleanly mutes output; sliding right from muted automatically unmutes and raises volume.

## Build from Source

Requires macOS 13.0+ (Apple Silicon) with Xcode Command Line Tools (`xcode-select --install`).

```bash
chmod +x build.sh
./build.sh
open TrackpadVolumeSlider.app
```

> **Tip:** Drag `TrackpadVolumeSlider.app` into `/Applications` and enable **Launch at Login** from the Menu Bar icon.

## Permissions

- **Volume Control**: Works immediately out of the box — **no Accessibility permission required**.
- **Freeze Cursor While Sliding *(Optional)***: Only if you enable *Freeze Cursor While Sliding* in the menu bar, macOS will prompt you to grant Accessibility access (`System Settings -> Privacy & Security -> Accessibility`) so the app can suppress cursor movement while your finger is sliding in the top strip.

## Architecture

| File | Responsibility |
| :--- | :--- |
| `Sources/MultitouchBridge.h` & `.c` | Dynamically loads `MultitouchSupport.framework` (`dlopen`), maps the 64-bit `MTTouch` struct (96 bytes), and streams normalized `(x, y)` coordinates. |
| `Sources/TrackpadManager.swift` | Lock-protected gesture state machine (`.idle` -> `.armed` -> `.sliding`), anti-wander protection, wake-from-sleep recovery, and optional `CGEventTap` cursor freeze. |
| `Sources/VolumeController.swift` | Non-blocking coalesced `CoreAudio` volume & mute controller (`VirtualMainVolume` with automatic per-channel fallback). |
| `Sources/VolumeHUDWindow.swift` | Non-activating translucent `NSPanel` HUD capsule with SF Symbols and auto-fade animation. |
| `Sources/TrackpadVisualizer.swift` | Interactive real-time trackpad canvas with live strip thickness and sensitivity sliders. |
| `Sources/AppDelegate.swift` | Menu Bar (`NSStatusItem`) UI, UserDefaults persistence, and `LaunchAgents` login item toggle. |

## نظرة سريعة بالعربية

**Trackpad Volume Slider** هو تطبيق macOS خفيف وأصلي (Swift + C) يتيح لك رفع وخفض صوت الماكبوك بمجرد سحب إصبع واحد يميناً أو يساراً على **الشريط العلوي الرفيع فقط** من التراك باد (افتراضياً أعلى **12%**)، بينما يبقى باقي التراك باد يعمل بشكل طبيعي تماماً بدون أي تداخل.

- **تحكم فوري بدون تأخير** عبر `CoreAudio` مباشرة، ويتوقف الصوت في نفس لحظة توقف إصبعك.
- **حماية ذكية ضد اللمسات العشوائية**: لا يتفعل إلا إذا بدأ اللمس داخل الشريط العلوي وبإصبع واحد.
- **معاينة حية للتراك باد**: نافذة تفاعلية تعرض مكان إصبعك لحظياً وتتيح تعديل سماكة الشريط العلوي وحساسية السحب.
- **تجميد المؤشر أثناء السحب (اختياري)** + **شريط صوت عائم (HUD)** + **تشغيل تلقائي مع النظام**.

## License

MIT License — Copyright (c) 2026 Mousa Owaynah (Dr. Max). See [LICENSE](LICENSE) for details.
