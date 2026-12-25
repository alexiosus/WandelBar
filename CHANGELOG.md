# Changelog

## 0.3.0

### New

- **Custom app icons:** choose from 13 Liquid Glass app icons—led by the new default **Midnight**
  icon alongside **Daylight**, **Prism**, **Graphite**, **Azure**, **Crimson**, **Emerald**,
  **Mint**, **Neon**, **Sunset**, **Dawn**, **Copper**, and **Amber**—from **Options (⋯) → App
  Icon…**. Your selection updates Finder, Spotlight, the Dock, and **About WandelBar**, and
  persists across launches and updates.
- **Hide menu bar icon:** keep WandelBar running in the background—reacting to wallpaper, Space,
  display, and lock-screen changes—without showing an icon in the menu bar. Launch WandelBar again
  from Applications, Spotlight, or Launchpad at any time to reveal the settings popover
  temporarily, or open a standalone settings window when the menu bar is crowded behind the camera
  notch.

### Improvements and fixes

- **External displays:** fixed an `"original wallpaper is not available"` error and prevented
  reverting to an older wallpaper when connecting an external display after applying a preset.
- **Displays without a menu bar:** secondary displays are now left untouched when **Displays have
  separate Spaces** is turned off, and any previously generated WandelBar image on those displays
  is automatically restored to the original wallpaper.
- **Wallpaper aspect ratio and placement:** WandelBar now reads placement modes (`Fill Screen`,
  `Fit to Screen`, `Stretch to Fill Screen`, and `Center`) and background fill colors directly from
  the macOS wallpaper store instead of relying on stale `NSWorkspace` scaling flags. This prevents
  wallpapers from stretching on ultrawide or secondary monitors and automatically repairs affected
  saved entries.
- **Faster wallpaper loading and third-party wallpaper apps:** readable wallpaper files load
  directly at full resolution without unnecessary QuickLook copies, wallpapers stored inside other
  apps' containers (such as Unsplash Wallpapers) no longer stall behind 30-second `qlmanage`
  timeouts, and missing wallpaper files fail immediately without delaying the preset catalog.

## 0.2.0

### New

- **Community Gallery:** browse approved preset packages with expandable previews, directly
  from the preset catalog. Previously loaded previews are available offline.
- **Share to Discussions:** prepare a post, a preset package and a sharp preview using the sample
  or current wallpaper. Drag all attachments into GitHub together and publish when ready.
- **Preset organization:** search names and tags, filter favorites, and undo the last preset application.
- **First-launch guidance:** a one-time reminder helps you disable the macOS menu bar background.
- **About and maintenance:** official links, copyright, Ko-fi support, third-party notices and
  tools for removing unused textures and optionally cleaning the macOS wallpaper cache.
- **Installation and updates:** signed and notarized releases, Homebrew support, and in-app
  update checks with optional automatic downloads and installation.

### Improvements and fixes

- Preset import and export run in the background and can be cancelled. Import lets you select
  presets, preserves existing names and rejects damaged or unsafe packages.
- Imported presets now show the correct wallpaper in the catalog, with more reliable preview refreshes.
- Fixed texture scaling in preset previews so fade transitions match the desktop treatment.
- Utility windows are easier to find in the Dock and bring back to the foreground.
- Fixed the missing Applications folder icon in the DMG installer on macOS Tahoe.
- Improved cleanup of unused wallpapers. System cache cleanup is off by default, avoiding its
  unsolicited cross-app access prompt on launch.

## 0.1.0

- Initial public release with editable menu bar treatments, built-in presets, custom textures,
  per-Space settings and wallpaper restoration.
