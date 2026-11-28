# Contributing to PrismLauncher

Use an Apple Silicon Mac with macOS 14 or later and Xcode 16 or later. Open
`PrismLauncher.xcodeproj`, select **PrismLauncher**, and build with **Command–R**.
Run `swift test` before submitting a change.

- Put layout, search, and organization rules in `Sources/PrismCore`. Use
  fixture app bundles in `Tests/PrismCoreTests` for filesystem tests.
- Use public macOS APIs. Test activation changes through the Dock, the menu
  bar, and the global shortcut. Include another Space or a full-screen app
  if your change affects window presentation.
- Include the configured display layout and input method when reporting
  gesture or animation problems. For UI changes, add a screenshot from macOS
  with personal window content and app inventories redacted.
- Keep pull requests focused and describe how you verified the change.

The project is released under the [MIT License](LICENSE). Report security issues
using the instructions in [SECURITY.md](SECURITY.md).
