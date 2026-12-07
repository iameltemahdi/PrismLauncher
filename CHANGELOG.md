# Changelog

## v3.0.1

- Keep app tiles mounted as you swipe from one page to the next.
- Move the grid continuously from the swipe into the settling animation and prepare the next page afterward.

## v2.2.8

- Start dismissing the launcher as soon as you click an app tile, while macOS opens the app.
- Remove the focus outline from ordinary tile clicks. Keep visible keyboard focus and multi-selection.
- Open a tile when a press is released over it without starting a drag, even after a brief hold.
- Refine page, folder, and launcher transitions and reduce grid redraws during animation.

## v2.2.7

- Kept Prism Rocket and added the Search Grid, Color Grid, and Classic Rocket icons.
- Moved Layout to the top of Interface settings.
- Enabled drag reordering from sorted grids and immediate folder creation on a center drop.
- Preserved saved icons, layouts, and folders across updates.

## Previous development builds

- Extended the launcher to the display edges so live glass covers the system
  Dock. Page indicators sit near the bottom edge.
- Added live click-drag paging on empty space and kept click-to-dismiss.
- Added paging for smooth vertical mouse-wheel events in Paged mode.

### Dock and appearance update

- Added a native Dock icon and click-to-toggle behavior.
- Raised the launcher above app windows and the menu bar on the selected display.
- Added a menu-bar icon toggle, animation speed, blur and tint controls, visual
  and spacing presets, and a live Settings preview.
- Added release update discovery and GitHub contribution templates.

## 4.4.0 · Development build

- Click empty launcher space to close the active folder, selection, or search, then dismiss.
- Added finger-tracked horizontal paging, debounced wheel paging on both axes, and keyboard page navigation.
- Added edge paging while dragging, insertion guides, and a glass preview before creating folders.
- Switched blurred backgrounds to live AppKit glass and limited swipe updates to page position.

## 4.3.0

- Kept the launcher below system controls and dismissed it when another app takes focus.
- Indexed search, cached layout order, and prefetched icons for the first page.
- Refined spring motion for launcher presentation, paging, search, folders, and tiles.
- Added selection-aware actions and native drag-to-Dock for selected apps.
- Added an options menu to Search.

## 4.2.0

- Removed the in-launcher dock, its settings, and pin actions.
- Redesigned the search field, folder surfaces, and page indicators.
- Refined opening, paging, and folder motion with support for Reduce Motion.
- Cached wallpaper blur and prepared app icons off the main thread.
- Introduced the silver rocket app icon.

## 1.1.0

- The launcher stays in the menu bar until its grid icon is clicked.
- Simplified the main view to app and folder tiles, search, and page dots.
- Grouped macOS utilities on fresh layouts and simplified folder drag and drop.
- Made the Prism Dock optional and off by default.

## 1.0.0

- Added native application discovery, search, paged and scrolling layouts, custom
  folders and names, hiding, and Prism Dock pins.
- Added the five-tab Settings window, wallpaper and glass backgrounds, and four
  original icons.
- Added shortcut recording, optional F4 and pointer-corner activation, trackpad
  interactions, and macOS login-item registration.
- Added configuration backups, confirmed bundle removal, and optional GitHub
  release checks.
