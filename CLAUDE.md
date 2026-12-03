# Toolbelt

A native macOS app in SwiftUI. It runs on this Mac only, with a local
SwiftData database and no server.

## Layout

- `Sources/Toolbelt/` the app. `App.swift` has the window, menus, and the database location.
- `Sources/ToolbeltKit/` rules and data logic with no SwiftUI. Tests in `Tests/ToolbeltKitTests/`.
- `Package.swift` a Swift package. There is no Xcode project.
- `build.sh` builds, signs, and installs `~/Applications/Toolbelt.app`.
- `Icon/AppIcon.icon` the app icon, an Icon Composer file (JSON plus SVG layers). `build.sh` compiles it with `tools/make_icon.sh`; `tools/icon_review.sh` renders every look into one PNG.
- `docs/` the brief, the screen index, and the user stories, when they exist.

## Build and check

- Build and install: `./build.sh`. Add `--open` to restart the app with the new build. The build shows warnings; fix them.
- Without the release certificate, `build.sh` signs with `Toolbelt Local Signing`, made once per Mac by `tools/make_local_cert.sh`, so permissions survive rebuilds. Never sign ad hoc on purpose: each ad hoc build asks for permissions again.
- Unit tests: `swift test --scratch-path ~/Library/Developer/Toolbelt/test-build`.
- Self-test (the app's real functions on a /tmp store): `tools/selftest.sh`. Exit 0 when every check passes. Add a check for every story with logic in `SelfTest.swift`.
- After every UI change, take snapshots with sample data and look at them: `tools/snap.sh`.
  It writes `/tmp/Toolbelt-shots/<page>-light.png` and `-dark.png` for every sidebar page, and `settings-<tab>-light.png` and `-dark.png` for every Settings tab, then quits. `APP_SNAPSHOT_PAGES=all,settings tools/snap.sh` limits the pages.
  For a panel, sheet, or popover, add a capture to `Snapshot.swift` like the Settings loop.
- Snapshots, seed data, and the self-test refuse to run without `APP_STORE` in /tmp.
- Never test against the real database in `~/Library/Application Support/Toolbelt/`.
- Then check the grid: `tools/grid-lint.sh` and `swift tools/check-layout.swift /tmp/Toolbelt-shots/*-layout.json`. Both print PASS.
- A change is done when the build has no errors, the grid checks pass, and you looked at the light and dark snapshots.

## Design rules

- Use Apple's controls and system styles. Only the accent color is custom: `UI/Theme.swift` (`ThemeStore.defaultID`). People change it, and light or dark mode, in Settings > Appearance.
- Views use `.tint`, `Palette.accent`, `Palette.accentText` (accent-colored text), and `Palette.onAccent` (text on an accent fill). Never hard-code colors, radii, or durations in views.
- Compare accents: add `APP_ACCENT=<id>` to the snapshot command.
- Spacing comes from `Space` in `UI/Grid.swift`, on a 4 pt grid. Mark custom pages and cards with `.gridArea` and `.gridProbe`.
- Windows open calm: `.noInitialFocus()` on every window and sheet (no focus ring or selected text on open), `.fitsContent()` on sheets and Settings tabs (no scroll bar with nothing to scroll). System scroll bars. Both in `UI/WindowBehavior.swift`.
- Settings: one tab per topic in `SettingsView.swift`, one grouped Form per tab. Add a case to `SettingsTab` for a new tab.
- Window chrome (title bar, toolbar, sidebar, menus, sheets) stays system. Buttons use system styles, like `.borderedProminent`.
- Colors: `.primary`, `.secondary`, `.tint`, and system colors. Never fixed grays or white for text.
- Every action has a menu bar item and a keyboard shortcut.
- `Label` for icon and text pairs. SF Symbols for icons.
- `ContentUnavailableView` for empty states.
- Liquid Glass belongs to floating controls only, never to content.

## Skills

The bama plugin has a skill for each step: `mac-design` (design rules),
`design-system` (accent and tokens), `layout-grid`, `ux-design`,
`swift-swiftui`, `os-integrations`, `performance`, `build-and-verify`,
`test-mac-app`, `app-icon`, `user-stories`, and `improve-loop`. Use them.

## Releases

- Sign every release with the `Toolbelt Code Signing` certificate in the login Keychain, so people keep their permissions when they update. `build.sh` uses it when it's there, and `tools/make_dmg.sh` refuses anything else.
- Never release an ad hoc build, replace the certificate, or change the app ID `com.birhanu.toolbelt`. Each of those makes everyone grant permissions again.
- The certificate's private key stays out of the repo. Keep a backup of it outside this Mac.
- Sparkle installs updates. Its private signing key is also in the login Keychain and also needs a backup outside this Mac (`generate_keys -x <file>`, in the Sparkle artifacts). Never replace it, or installed copies reject every update.
- To release: raise `CFBundleShortVersionString` in `Info.plist.in`, run `./build.sh` and `tools/make_dmg.sh "What's new"`, then attach both `Toolbelt.dmg` and `appcast.xml`, with those exact names, to a GitHub release tagged `vX.Y`. The download link on birhanu.dev/toolbelt and the update check in the app depend on them.

## Git

- Commit after each working change, with a message that says what the user can now do.
