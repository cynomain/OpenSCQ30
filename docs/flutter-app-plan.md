# OpenSCQ30 Flutter App Plan

A cross-platform Flutter client for `openscq30-lib` targeting **Android** and **Windows** first (with Linux/macOS supported via the same Rust FFI bridge). Designed as a tactile headphone companion rather than a generic settings form.

## 1. Goals & UX Philosophy

The original COSMIC/Android UI renders every `CategoryId` as a flat list of toggles, dropdowns, and text inputs. This app groups the same `openscq30-lib` settings into purpose-built surfaces while keeping a clean fallback renderer for device-specific or future settings so all 40+ Soundcore models work without missing controls:

| Destination | Purpose | Key Controls |
| --- | --- | --- |
| **Overview (Home)** | Glanceable device control center | Hero headphone card with visual L/R/Case battery arcs & charging badges; 3-way Ambient Sound Mode switcher (ANC / Normal / Transparency) with contextual sub-controls (ANC mode, manual/adaptive slider, wind noise suppression); one-tap Quick Presets strip. |
| **Equalizer** | Interactive sound shaping | Interactive multi-band frequency curve canvas + vertical band sliders (direct drag, reset to flat); horizontal preset chips with mini curve thumbnails; custom profile save/load/delete and import/export sheet. |
| **Controls** | Gestures & device features | Visual Left/Right touch/button gesture mapper grouped by earbud & gesture; smart feature cards (Gaming Mode, LDAC, Spatial Audio, Dual Connections, Volume Limiter, Lights hue wheel, Auto Power Off, Sleep A30 Alarms); fallback renderer for any remaining `SettingId`. |
| **Devices & Look** | Pairing, Demo Mode & Appearance | Saved devices with one-tap connect/unpair; Bluetooth pairing flow + built-in Demo Mode for all 40+ models; live Design System switcher (**M3E** vs **Prism UI**), Prism color style (`vivid`, `tinted`, `soft`, `monochrome`), Dynamic System Color toggle + custom seed swatches, and Light/Dark/System theme mode. |

### Responsive Layout
- **Android / compact (`< 720dp`)**: Bottom navigation (`NavigationBar` in M3E, floating `NavigationDock` in Prism UI), single-column cards, bottom sheets for pairing/presets.
- **Windows / wide (`>= 720dp`)**: Side navigation (`NavigationRail` in M3E, `NavigationSidebar` in Prism UI), two-column overview dashboard and side-by-side EQ curve + presets.

## 2. Dual Design System & Theming

The app lets the user switch seamlessly at runtime between two distinct UI systems without losing device state:

1. **Material 3 Expressive (`m3e_core` + `material_ui`)**:
   - Uses `M3ESegmentedList` / `M3ESegmentedItem`, `M3EExpandable`, `M3ESlider`, `M3EProgressIndicator`, `M3ELoadingIndicator`, `M3ETypography`, and expressive M3 color schemes (`ColorScheme.fromSeed` / Android Material You dynamic colors via `dynamic_color`).
2. **Prism UI (`prism_ui`)**:
   - Uses `PrismApp`, `PrismScaffold`, `NavigationDock` / `NavigationSidebar`, `Surface`, `ListRow`, `SegmentedControl`, `Switch`, `Slider`, `Chip`, and `LiquidGlass` effects.
   - Supports all 4 Prism styles (`vivid`, `tinted`, `soft`, `monochrome`) driven by the same dynamic/seed color and light/dark brightness.

Both themes read from a single `ThemeController` (persisted via `shared_preferences`):
- `designSystem`: `m3e` | `prism`
- `themeMode`: `system` | `light` | `dark`
- `useDynamicColor`: `bool` (uses OS wallpaper/accent color via `dynamic_color` when available, falling back to `seedColor`)
- `seedColor`: customizable accent color
- `prismStyle`: `vivid` | `tinted` | `soft` | `monochrome`

## 3. Architecture & Rust FFI Bridge

Instead of introducing heavy codegen tooling, we add a minimal C-ABI crate (`flutter_ffi`) to the existing Cargo workspace. Because `openscq30-lib` already derives `serde::Serialize` / `Deserialize` for `PairedDevice`, `DeviceModel`, `ConnectionDescriptor`, `CategoryId`, `SettingId`, `Setting`, `Value`, and `QuickPreset`, the bridge is ~12 `extern "C"` JSON-passing functions backed by a single Tokio runtime.

```
flutter_app (Dart / Flutter)
  ├── UI (M3E Shell | Prism Shell) -> shared Domain Screens & Widgets
  ├── AppController + ThemeController (ChangeNotifier)
  └── OpenSCQ30Repository
        └── FfiOpenSCQ30Repository (dart:ffi -> libopenscq30_flutter_ffi.{dll,so,dylib})
              ├── Windows / Linux / macOS: openscq30-lib native RFCOMM backends directly
              └── Android: Kotlin MethodChannel (BluetoothSocket RFCOMM) <-> FFI byte bridge
```

### Core FFI Surface (`flutter_ffi`)
- `openscq30_init(db_path)` — initializes i18n, Tokio runtime, and `OpenSCQ30Session`.
- `openscq30_device_models()` — returns all supported `DeviceModel` codes + localized names.
- `openscq30_paired_devices()` / `openscq30_pair(...)` / `openscq30_unpair(...)`
- `openscq30_list_devices(model, is_demo)` — lists real Bluetooth devices (desktop) or demo devices (all platforms).
- `openscq30_connect(mac_address)` / `openscq30_disconnect()`
- `openscq30_device_state()` — returns current `model`, `connectionStatus`, ordered `categories`, localized `settings`, and `quickPresets` snapshot.
- `openscq30_set_settings(json)` — batches `(SettingId, Value)` updates to the active device.
- `openscq30_quick_preset_action(json)` — save / toggle field / activate / delete quick presets.
- `openscq30_poll_revision()` — monotonic revision counter bumped by `watch_for_changes()` / `connection_status()` tasks so Dart refreshes reactively without blocking threads.
- `openscq30_android_rfcomm_*` — optional foreign RFCOMM hook for Android's `BluetoothSocket` bridge.
- `openscq30_free_string(ptr)` — frees Rust-allocated C strings.

## 4. Platform Build Priority

### Priority 1: Android (`flutter_app/android`)
- Permissions in `AndroidManifest.xml`: `BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN` (Android 12+), legacy `BLUETOOTH`/`BLUETOOTH_ADMIN` (<= Android 11).
- `MainActivity.kt` exposes `com.oppzippy.openscq30/bluetooth` `MethodChannel` + `EventChannel` for bonded devices and RFCOMM socket I/O.
- Native `.so` built with `cargo ndk` (or `cargo build --target aarch64-linux-android`) into `android/app/src/main/jniLibs/<abi>/libopenscq30_flutter_ffi.so`.

### Priority 2: Windows (`flutter_app/windows`)
- `flutter_ffi` compiles to `openscq30_flutter_ffi.dll` with `cargo build --release -p openscq30-flutter-ffi` and is bundled next to the Flutter executable via `windows/runner/CMakeLists.txt`.
- Uses `openscq30-lib`'s built-in Windows Winsock RFCOMM backend (`connection_backend::windows`) with zero extra platform glue.

## 5. Verification Plan
1. `cargo check -p openscq30-flutter-ffi` and `cargo test -p openscq30-flutter-ffi` (verifies session, demo device connect, settings snapshot, EQ/ANC mutations, quick presets).
2. `flutter analyze` in `flutter_app/` (zero errors/warnings).
3. `flutter test` in `flutter_app/` (unit tests for setting grouping/parsing + widget tests covering both M3E and Prism UI modes, theme/dark-mode switching, Overview ANC/battery rendering, and interactive EQ).
