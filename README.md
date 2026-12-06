# Tertiary Weather

A native **iOS** weather app built with **SwiftUI**. Search for any city or place, pull live
current conditions from the free **[Open-Meteo](https://open-meteo.com)** API, and find
eateries, attractions and train stations near you or in any city you travel to on an
**Apple Map** — all behind a clean bottom-tab navigation. Universal
(iPhone + iPad), available on the **App Store** as *Tertiary Weather*.

<a href="https://apps.apple.com/us/app/tertiary-weather/id6785375222">
  <img src="https://toolbox.marketingtools.apple.com/api/v2/badges/download-on-the-app-store/black/en-us" alt="Download on the App Store" height="54">
</a>

![Tertiary Weather — Weather tab](screenshot.png)

## Features

- 📍 **Auto-detect current location** — on launch the app takes a fresh GPS fix (best accuracy,
  stale/coarse fixes ignored, precise location requested when only approximate is allowed) plus
  reverse geocoding, and shows the local weather and time; a `location` button re-detects on demand.
- 🔎 **Search any city or place** — free-text geocoding via Open-Meteo.
- 🌡️ **Live current weather** — temperature, feels-like, humidity, wind, and a WMO
  condition label with a matching SF Symbol (day/night aware).
- 🕐 **Live local time** — a running clock for the loaded place, in its own time zone.
- 🌍 **World Time** — a world-clock tab with live times for your chosen cities
  (add/remove/reorder, UTC-offset vs your device), each with its **current temperature and
  condition** (sunny, cloudy, rainy…) from Open-Meteo. Add **any city in the
  world**: pick from a popular list or search by name (e.g. Chongqing, Ipoh) and the city's
  time zone is looked up via Open-Meteo geocoding.
- 🌫️ **Air quality** — Singapore's official 24-hour PSI from NEA (every region, PM2.5, health
  advice); US AQI elsewhere.
- 📍 **Nearby (for locals and travellers)** — an Apple Map at street level on your GPS location,
  or on any **city, area or address you search** (e.g. *Shibuya, Tokyo*), showing **eateries**,
  **tourist attractions** or **train stations** from Apple Maps points of interest. Switch to
  **Earth view** (satellite imagery with road names) and open **Street View** (Apple Look Around)
  for a place or the map centre. Tap a place for its address, website, Street View and walking
  directions.
- 🧭 **Bottom-tab navigation** — Weather, World Time, Nearby, Feedback (→ WhatsApp), and About.
- 🌦️ **Weather-concept theme** — the sky *is* the theme: a dynamic gradient background that
  matches the current condition (clear/cloudy/rain/snow/storm; day palette in Light, night palette in Dark),
  with solid white cards (dark blue in Dark) on top, under a colourful city-view hero banner (sun, clouds,
  skyline) in place of a plain title.
- 🌓 **Light / Dark / System theme** — chosen in About, Light by default and applied to every
  tab: light blue (`#E2EFFF`) pages with white cards in Light, dark blue (`#0B1733`) pages with
  navy cards in Dark (`Background` / `Card` colour sets). Set on the window
  (`overrideUserInterfaceStyle` via `WindowAppearance`), stored in `@AppStorage("appearance")`.
- ♿ **HIG-friendly** — Dynamic Type, SF Symbols, 44pt hit targets, VoiceOver labels.

## Tech Stack

| Layer | Choice |
|-------|--------|
| UI | SwiftUI (iOS 17+), `@Observable` state |
| Maps | MapKit (`Map` + `Marker`) |
| Networking | `URLSession` async/await |
| Data source | [Open-Meteo](https://open-meteo.com) geocoding + forecast APIs (no key required) |
| Project gen | [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`) |

## Architecture

```
Sources/
├── WeatherApp.swift        # @main App entry
├── MainTabView.swift       # Root TabView: Weather / World Time / Nearby / Feedback / About
├── WeatherView.swift       # Hero banner, search field, weather card + live clock, air quality
├── WeatherViewModel.swift  # @Observable: idle / loading / loaded / failed + locate-me
├── WeatherService.swift    # Open-Meteo geocoding (top match + multi-result search) + forecast
├── AirQuality.swift        # NEA PSI (Singapore) / Open-Meteo US AQI card
├── WeatherModels.swift     # Codable models + WMO code → label/symbol
├── LocationProvider.swift  # One-shot async GPS fix (best accuracy, fresh fixes only)
├── WorldClockView.swift    # World Time tab: live city clocks + weather + worldwide city search
├── NearbyView.swift        # Nearby tab: place search, POIs, Earth view, Street View (Look Around)
├── FeedbackView.swift      # Title + Message → WhatsApp (wa.me)
├── AboutView.swift         # App / appearance (theme) / developer / data-source / version cards
└── Theme.swift             # Color tokens, card surfaces, sky gradients + Appearance setting
art/
├── hero_city.svg           # Source art for the hero banner (shared with the Android app)
└── hero_city.py            # Generates the SVG; render: rsvg-convert -w 2400 -h 800 hero_city.svg
ExportOptions.plist         # App Store export (manual signing, WeatherApp_AppStore profile)
CHANGELOG.md                # Release notes (top entry feeds App Store "What's New")
Resources/
├── Info.plist              # Endpoints + optional OpenMeteoAPIKey
└── Assets.xcassets         # Accent / Card / Background / SubText color sets, HeroCity banner, AppIcon
```

## Getting Started

**Requirements:** macOS with Xcode 17+, [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`).

```bash
# 1. Generate the Xcode project from project.yml
xcodegen generate

# 2. Open and run
open WeatherApp.xcodeproj
#    ⌘R on an iPhone simulator or a signed physical device

# …or build from the CLI for the simulator
xcodebuild -project WeatherApp.xcodeproj -scheme WeatherApp \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

> `WeatherApp.xcodeproj` is generated from `project.yml` and is git-ignored — run
> `xcodegen generate` after cloning.

**Debug launch arguments** (screenshots / QA, Debug builds only): `-initialTab 2` opens Nearby,
`-appearance light|dark` sets the theme, `-nearbyQuery "Shibuya, Tokyo"` searches a place in
Nearby, `-nearbyStreetView 1` opens Street View for the nearest result.

## Configuration

Open-Meteo's free tier needs **no API key**. The forecast/geocoding endpoints (and an optional
`OpenMeteoAPIKey` for the commercial tier) live in `Resources/Info.plist` and are read at
runtime by `WeatherService` — set the key there and it's appended automatically.

## Data Source

Weather and geocoding data © [Open-Meteo.com](https://open-meteo.com), licensed under
CC BY 4.0.

## Acknowledgements

Developed by [Tertiary Infotech Academy Pte Ltd](https://www.tertiaryinfotech.com).
