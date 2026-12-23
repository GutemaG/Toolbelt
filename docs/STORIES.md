# Toolbelt stories

Snapshot pages (no reference app): `popover-launcher`, `popover-clipboard`,
`panel-launcher`, `panel-clipboard`, `settings-general`, `settings-clipboard`,
`settings-shortcuts`, `permission-accessibility`.

## Seed data

- 30 ClipItems: plain text, code, links, two images; copied from Safari,
  Xcode, Notes, Terminal, Messages; three pinned; spread over the last week.
- AppLaunch rows for Safari (40), Xcode (25), Ghostty (18), Notes (6), so
  ranking is visible.

## M1 Core loop

### S-001 Open Toolbelt from the menu bar
As the user, I click the Toolbelt icon in the menu bar and a popover opens
with two tabs, Launcher and Clipboard.
Screens: popover-launcher, popover-clipboard
Acceptance:
- [snap] The popover shows a segmented control with Launcher and Clipboard; the last used tab is selected.
- [manual] The app has no Dock icon and no app switcher entry.
- [manual] Clicking outside the popover or pressing Escape closes it.
- [self] Command-1 and Command-2 switch tabs while the popover is open.
UX:
- Flow: click the menu bar icon -> popover opens on the last used tool, search field has focus -> Command-1 / Command-2 or the segmented control switches tool -> Escape, a click outside, or a second click on the icon closes it
- Surface: popover attached to the menu bar icon (a few related choices tied to one control); about 360 × 480 pt, never opens another popover
- States: first open shows Launcher; each tab owns its own empty state (S-003, S-008)
- Words: segment labels "Launcher" and "Clipboard"; menu bar icon tooltip "Toolbelt"; segment tooltips "Find and open apps (⌘1)", "Search clipboard history (⌘2)"
- Access: menu bar icon VoiceOver label "Toolbelt"; segmented control reads "Tool, Launcher, 1 of 2"; focus goes to the search field on open; Reduce Motion skips the popover slide
Status: done

### S-002 Record copied text and links
As the user, I copy text or a link in any app and it appears at the top of
my clipboard history.
Depends: S-001
Acceptance:
- [unit] A pasteboard change with a string creates a ClipItem of kind text; a string that parses as an http(s) URL creates kind link.
- [unit] Copying the same text again moves the existing item to the top instead of adding a duplicate.
- [unit] The source app's bundle id and the copy time are stored.
- [self] Items are still there after quitting and relaunching the app.
UX:
- Flow: Command-C in any app -> within half a second the clip is at the top of Recent -> no alert, no sound
- Surface: none; background recording, result shows in the Clipboard tab (information that needs no action stays inline)
- States: a duplicate copy moves the existing clip to the top with its new time; nothing to show for errors, a failed read is skipped and logged
- Words: none new
- Access: nothing on screen to read
Status: done

### S-003 Browse clipboard history
As the user, I open the Clipboard tab and see my recent copies, newest first.
Screens: popover-clipboard
Depends: S-002
Acceptance:
- [snap] Each row shows a one-line preview, the source app icon, and a relative time ("2 min ago").
- [snap] Links show the host name and a link symbol.
- [snap] With no history, an empty state says how to start ("Copy something and it shows up here").
UX:
- Flow: Command-2 or the Clipboard segment -> list of clips, newest first, first row selected -> Up/Down move -> Escape closes
- Surface: list in the popover's Clipboard tab (a place people come back to)
- States: empty "No Clips Yet" with "Copy something and it shows up here."; too much: preview is one line with a tail ellipsis and the first 500 characters in the tooltip; 500 rows scroll smoothly (lazy list)
- Words: section header "Recent"; relative times "Just now", "2 min ago", "Yesterday", then a short date
- Access: row reads "<preview>, from <source app>, <time>"; link rows add "link"; icon has no separate VoiceOver stop
Status: done

### S-004 Copy a past item back to the clipboard
As the user, I select a row and press Return (or click it) to put it back on
the clipboard.
Screens: popover-clipboard
Depends: S-003
Acceptance:
- [unit] Choosing an item writes its contents to the general pasteboard and moves it to the top.
- [unit] Toolbelt does not record its own write as a new item.
- [manual] The popover closes and Command-V in another app pastes the item.
UX:
- Flow: select a row -> Return, double-click, or click -> clip is copied, moves to the top, popover closes -> Command-V in the app pastes it
- Surface: inline action on the row (changes one value already on screen); in the popover Return means Copy, in the clipboard panel (S-012) Return means Paste, and each surface's footer says which
- States: done: popover closes at once, which is the feedback; reopening shows the clip at the top
- Words: footer hint "↩ Copy"; row hover tooltip "Copy this clip (↩)"
- Access: Return on the focused row copies; VoiceOver custom action "Copy"
Status: done

### S-005 Search clipboard history
As the user, I type in the search field above the list to filter history.
Screens: popover-clipboard
Depends: S-003
Acceptance:
- [unit] Search matches anywhere in the text, ignoring case and accents.
- [snap] Matching text in each row is highlighted.
- [self] Filtering 500 items takes under 16 ms.
- [snap] No matches shows "No clips match '<query>'".
UX:
- Flow: Clipboard tab opens with the search field focused -> type -> list filters on every keystroke, first match selected -> Escape clears the search, a second Escape closes
- Surface: inline search field at the top of the tab (changes one value on screen)
- States: no matches "No Results" with "No clips match “<query>”."; clearing the field brings back the full list with the old selection
- Words: placeholder "Search Clips"; clear button tooltip "Clear the search"
- Access: field VoiceOver label "Search clips"; result count announced after typing pauses ("12 clips"); highlight uses bold weight as well as accent color
Status: done

### S-006 Find an app by typing
As the user, I type a few letters in the Launcher tab and see matching apps.
Screens: popover-launcher
Depends: S-001
Acceptance:
- [unit] Apps are indexed from /Applications, ~/Applications, /System/Applications and their Utilities folders.
- [unit] Fuzzy match: "vsc" finds Visual Studio Code, "gst" finds Ghostty; prefix matches rank above fuzzy ones.
- [snap] Each result shows the app icon and name; the first result is selected.
- [self] A newly installed app appears without restarting Toolbelt.
UX:
- Flow: Command-1 or the Launcher segment -> search field focused -> type -> results update per keystroke, first result selected -> Up/Down move -> Escape clears, then closes
- Surface: inline search field and result list in the popover's Launcher tab (changes one value on screen)
- States: indexing on first run shows Frequent from cache and never blocks typing; no matches "No Results" with "No apps match “<query>”."; long app names truncate with the full name in the tooltip
- Words: placeholder "Search Apps"; matched letters in bold
- Access: result reads "<app name>, application"; matched letters use bold, not color alone
Status: done

### S-007 Launch an app with Return
As the user, I press Return on the selected result and the app opens or comes
to the front.
Screens: popover-launcher
Depends: S-006
Acceptance:
- [manual] Return opens the app, or activates it if it is already running, and the popover closes.
- [unit] Each launch increments the app's AppLaunch count and sets last launched at.
UX:
- Flow: selected result -> Return, double-click, or click -> app opens or comes to the front, popover closes -> nothing to undo
- Surface: inline action on the result row
- States: an app that was moved or deleted shows inline under the row "Unable to open <app>. It may have been moved or deleted." and is dropped from the index on the next refresh
- Words: footer hint "↩ Open"; row tooltip "Open <app> (↩)"; running apps show a small dot plus the word "Running" for VoiceOver
- Access: Return on the focused row opens; VoiceOver custom action "Open"
Status: done

### S-008 Rank launcher results by how often I use them
As the user, the apps I open most appear first, and with an empty query I
see my most used apps.
Screens: popover-launcher
Depends: S-007
Acceptance:
- [unit] Among equal match quality, higher launch count and more recent use rank first.
- [snap] With an empty query the list shows the top eight apps by usage under the heading "Frequent".
UX:
- Flow: open the Launcher with an empty search -> Frequent shows the top eight -> Return opens the first -> typing replaces Frequent with results ranked by match, then use
- Surface: same list in the Launcher tab, with a section header
- States: before any app has been opened, Frequent is replaced by "No Frequent Apps Yet" with "Apps you open from Toolbelt show up here." and an A–Z list below
- Words: section header "Frequent"; when searching, no header
- Access: section header is a VoiceOver heading
Status: done

## M2 Speed

### S-009 Open the launcher with Option-Space
As the user, I press Option-Space anywhere and a floating launcher panel
appears in the middle of the screen with the cursor in the search field.
Screens: panel-launcher
Depends: S-008
Acceptance:
- [manual] The shortcut works from any app, including full screen apps.
- [snap] The panel is a Liquid Glass floating panel with the same results as the Launcher tab.
- [manual] Pressing the shortcut again, Escape, or clicking elsewhere closes it and returns focus to the previous app.
Status: done

### S-010 Open clipboard history with Shift-Command-V
As the user, I press Shift-Command-V and a floating clipboard panel appears.
Screens: panel-clipboard
Depends: S-005
Acceptance:
- [manual] The shortcut works from any app; the search field has focus.
- [snap] The panel shows the list on the left and a preview of the selected item on the right.
Status: doing (needs the preview pane beside the list)

### S-011 Navigate lists with the keyboard
As the user, I move through results with the arrow keys and pick one with
Command-1 to Command-9.
Screens: panel-launcher, panel-clipboard
Depends: S-009, S-010
Acceptance:
- [self] Up and Down move the selection and keep it scrolled into view; typing keeps focus in search.
- [snap] Rows 1–9 show their Command-number hint.
- [self] Command-number picks that row.
Status: doing (arrows, Return, Tab and ⌘1/⌘2 for tools done; ⌘1–9 rows conflict with ⌘1/⌘2 tool switching)

### S-012 Paste straight into the front app
As the user, I press Return in the clipboard panel and the item is pasted
where my cursor was.
Screens: panel-clipboard, permission-accessibility
Depends: S-010
Acceptance:
- [manual] With Accessibility allowed, the panel closes, the previous app is focused, and the item is pasted.
- [manual] Without Accessibility, the item is copied and a sheet explains why pasting needs the permission, with a button that opens System Settings.
- [unit] Option-Return pastes as plain text (no formatting).
Status: done

## M3 Clips

### S-013 Pin a clip
As the user, I press Command-P on a row (or use its pin button) so it stays at
the top and is never removed.
Screens: popover-clipboard, panel-clipboard
Depends: S-003
Acceptance:
- [snap] Pinned items show in a "Pinned" section above "Recent".
- [unit] Pruning never removes pinned items.
Status: done

### S-014 Delete a clip
As the user, I press Delete on a row to remove it from history.
Depends: S-003
Acceptance:
- [unit] The item is removed from the store.
- [self] Command-Z right after brings it back.
Status: doing (delete done, Undo not yet)

### S-015 Clear history
As the user, I choose Clear History and every unpinned item is removed after I
confirm.
Depends: S-013
Acceptance:
- [snap] A confirmation names the count ("Clear 214 Clips?" with "Pinned clips stay.") and buttons "Clear History" and "Cancel".
- [unit] Only unpinned items are removed.
Status: done

### S-016 Record copied images
As the user, I copy an image or take a screenshot to the clipboard and it is
saved in history with a thumbnail.
Screens: popover-clipboard, panel-clipboard
Depends: S-002
Acceptance:
- [unit] PNG and TIFF pasteboard data create a kind image item; images over 10 MB are skipped.
- [snap] Rows show a thumbnail; the panel preview shows the full image and its pixel size.
- [manual] Choosing it puts the image back on the clipboard and pastes it into Preview.
Status: done

### S-017 Skip passwords and secret copies
As the user, things copied from password managers are never saved.
Depends: S-002
Acceptance:
- [unit] Items marked org.nspasteboard.ConcealedType or TransientType are ignored.
- [unit] Items from apps in the excluded list are ignored.
Status: done

### S-018 Keep history to a size limit
As the user, history keeps the last 500 unpinned items by default.
Depends: S-013
Acceptance:
- [unit] Adding item 501 removes the oldest unpinned item.
Status: done

## M4 System

### S-019 Change shortcuts in Settings
As the user, I record a different shortcut for each tool in Settings.
Screens: settings-shortcuts
Depends: S-009, S-010
Acceptance:
- [snap] Settings has a Shortcuts pane with a recorder per tool and a Clear button.
- [manual] A new shortcut works at once; a shortcut already used by the system shows a warning.
Status: todo

### S-020 Choose history size and excluded apps
As the user, I set how many items to keep and which apps are never recorded.
Screens: settings-clipboard
Depends: S-017, S-018
Acceptance:
- [snap] A picker offers 100, 500, 1000, 5000; an app list has add and remove buttons; 1Password and Keychain Access are in it by default.
- [unit] Lowering the size prunes right away.
Status: todo

### S-021 Start Toolbelt at login
As the user, I turn on "Open at login" in Settings.
Screens: settings-general
Acceptance:
- [manual] With it on, Toolbelt runs after a restart; the toggle reflects System Settings > Login Items.
Status: done

### S-022 Pause clipboard recording
As the user, I choose Pause Recording from the menu bar icon's menu so the
next copies are not saved.
Screens: popover-clipboard
Depends: S-002
Acceptance:
- [snap] While paused, the menu bar icon is dimmed and the Clipboard tab shows "Recording paused" with a Resume button.
- [unit] No items are recorded while paused.
Status: todo

## M5 Polish

### S-023 Act on a clip from its context menu
As the user, I right-click a row to Paste, Paste as Plain Text, Pin, Copy, or
Delete.
Depends: S-012, S-013, S-014
Acceptance:
- [snap] The context menu lists those actions with their shortcuts.
Status: todo

### S-024 Drag a clip into another app
As the user, I drag a row from the clipboard panel into another app.
Depends: S-010
Acceptance:
- [manual] Dragging text into Notes and an image into Finder works.
Status: todo

### S-025 Reach Settings, About and Quit from the menu bar
As the user, I right-click the menu bar icon to open Settings, About Toolbelt,
or Quit.
Screens: settings-general
Depends: S-001
Acceptance:
- [manual] Right-click shows the menu; Command-, in the popover opens Settings.
Status: done

### S-026 App icon
As the user, I see a Toolbelt icon in Settings, About, and Login Items.
Acceptance:
- [snap] The icon renders in light, dark, and tinted looks.
Status: todo

### S-027 Pin apps to the top of the Launcher
As the user, I pin the apps I use most so they show as a grid of icons at the
top of the Launcher, like pinned clips.
Screens: panel-launcher, popover-launcher
Depends: S-006
Acceptance:
- [snap] With an empty search, a "Pinned" grid of icons with names sits above Frequent, ending with an "Add…" tile (6 across in the panel, 4 in the popover).
- [self] Add… pins the chosen apps at the end; Move Left/Right reorders; Unpin removes; pinning again adds at the end.
- [manual] ⌘P or right-click > Pin on any app row pins it; pinned apps leave Frequent and show a pin in search results.
- [manual] Arrow keys move through the grid by column and row; Return opens the selected app.
- [snap] Add… switches the Launcher to "Choose Apps to Pin": every app with a pin button, search, Other App… and Done; nothing closes while picking.
- [manual] A pin button shows on the hovered or selected app row; dragging an app from Finder or the Dock onto the grid pins it.
UX:
- Flow: pin button on a row, ⌘P, right-click > Pin, drag onto the grid, or Add… > click apps in the pick list > Done (esc) -> tile appears at the end of the grid -> right-click a tile > Move Left / Move Right / Unpin / Show in Finder
- Surface: grid section inside the Launcher list (a place people come back to); Add… turns the list into a pick list in place (inline), Other App… uses the system Open panel
- States: no pinned apps shows only the Add… tile; an app that was moved or deleted drops out of the grid
- Words: "Pinned", "Add…", "Pin", "Unpin", "Move Left", "Move Right", "Show in Finder"; Open panel title "Pin Apps", button "Pin"; Add… tooltip "Pin apps to the top of the Launcher"
- Access: tiles are buttons that read the app name; arrows, Return and ⌘P work without a mouse
Status: done

## V2-M1 Settings and tool switches

### S-030 Open a sidebar Settings window
As the user, I open Settings (⌘, or the gear) and see a sidebar of pages grouped as Settings, Input, Capture, Windows, Tools, App, each with a small colored icon tile.
Screens: settings-settings, settings-launcher, settings-screenshots
Acceptance:
- [snap] Sidebar groups and pages match the brief; the selected page shows a header with its icon, title and one-line description.
- [snap] Each page is one grouped Form; no page scrolls when it fits.
- [self] Settings reopens on the last page.
Status: done

### S-031 See and grant permissions in one place
As the user, I see Accessibility and Screen Recording with On/Off status and what each is for, and a button that opens the right System Settings pane.
Screens: settings-settings
Depends: S-030
Acceptance:
- [snap] Each permission row has an icon, name, one-line purpose, and an "On" badge or "Allow…" button.
- [manual] Status updates within 2 seconds of granting in System Settings, without reopening the window.
Status: done

### S-032 Turn a tool on or off
As the user, I switch a tool off on its page and it disappears from the panel, its shortcut stops, and it uses no CPU.
Screens: settings-launcher, settings-screenshots
Depends: S-030
Acceptance:
- [self] A disabled tool has no registered shortcut, no status item and no running timers.
- [snap] Each tool page starts with an "Enabled" switch and the tool's shortcut.
Status: done

### S-033 Give a tool its own menu bar icon
As the user, I turn on "Show in menu bar" for a tool and it gets its own icon that opens just that tool.
Screens: settings-clipboard, settings-settings
Depends: S-032
Acceptance:
- [manual] The icon keeps its position after relaunch (autosaveName).
- [manual] Clicking it opens that tool alone; a Toolbelt icon still shows all tools.
- [self] Turning it off removes the item.
Status: done

### S-034 Order the tools in the menu bar panel
As the user, I move tools up and down and switch them on or off in "Menu bar panel", and the Toolbelt panel shows them in that order.
Screens: settings-settings
Depends: S-032
Acceptance:
- [snap] Rows have icon, name, description, up/down buttons and a switch, like the reference.
- [self] Order and switches survive relaunch.
Status: done

### S-035 Show or hide Toolbelt in the Dock and menu bar
As the user, I choose whether Toolbelt shows in the Dock and whether its main menu bar icon shows.
Screens: settings-settings
Depends: S-030
Acceptance:
- [manual] Show in Dock switches at once and Settings stays in front.
- [manual] Hiding the main icon is refused with a note when no tool has its own icon and no shortcut is set.
Status: done

## V2-M2 Screenshots

### S-040 Capture an area
As the user, I press ⇧⌘4-style shortcut (default ⌃⇧4), drag over the frozen screen, and the image is copied and saved.
Screens: overlay-select, settings-screenshots
Depends: S-031
Acceptance:
- [manual] The screen freezes, a crosshair and live size label follow the pointer; Escape cancels.
- [unit] The saved PNG is at Retina pixel size of the selection.
- [manual] The image is on the clipboard and in the save folder (default Desktop) named "Toolbelt <date> at <time>.png".
Status: done

### S-041 Capture a window or the whole screen
As the user, during selection I press Space to pick a window by hovering, or use the full-screen shortcut.
Depends: S-040
Acceptance:
- [manual] Space toggles window mode with a highlight on the hovered window; click captures it with its shadow off by default.
- [manual] The full-screen shortcut captures the display under the pointer.
Status: done

### S-042 Act on a capture from the preview
As the user, after a capture a small preview appears in a corner where I can copy, save, show in Finder, drag it out, or close it.
Screens: capture-preview
Depends: S-040
Acceptance:
- [snap] Preview shows the thumbnail and buttons; it hides after 6 seconds unless hovered.
- [manual] Dragging the thumbnail into another app drops the image.
Status: done

### S-043 Choose screenshot options
As the user, I set the save folder, file format (PNG/JPEG/HEIC), copy-to-clipboard, show preview, and include cursor.
Screens: settings-screenshots
Depends: S-040
Acceptance:
- [snap] Options are on the Screenshots page.
- [unit] File names and formats follow the options.
Status: done

## V2-M3 Recording

### S-050 Record an area, window or screen
As the user, I start a recording from the shortcut or the Recording tool, pick an area, window or screen, and it records to MP4.
Screens: overlay-select, settings-recording
Depends: S-040
Acceptance:
- [manual] A 3-2-1 countdown, then recording; the selected area keeps a thin outline that is not in the video.
- [manual] The file plays in QuickTime at the selection's pixel size.
Status: doing (no 3-2-1 countdown yet)

### S-051 Stop a recording from the menu bar
As the user, the menu bar shows a stop button with elapsed time while recording; clicking it or pressing the shortcut again stops and saves.
Depends: S-050
Acceptance:
- [manual] The timer updates every second; stop saves within a second and shows the capture preview.
Status: done

### S-052 Choose recording options
As the user, I turn on system audio, microphone, show clicks and show cursor, and pick MP4 or MOV.
Screens: settings-recording
Depends: S-050
Acceptance:
- [manual] With microphone on, macOS asks for microphone access once; the file has audio.
- [snap] Options are on the Recording page.
Status: done (MP4 only, no MOV choice)

## V2-M4 Small tools

### S-060 Pick a color from the screen
As the user, I press the Colors shortcut, move a magnifier over the screen, and click to copy the color as hex.
Screens: settings-colors
Acceptance:
- [manual] Click copies "#RRGGBB"; ⌥-click copies "rgb(r, g, b)"; Escape cancels. Uses NSColorSampler (no Screen Recording needed).
- [snap] The Colors page lists the last 12 picked colors; clicking one copies it.
Status: done

### S-061 Keep the Mac awake
As the user, I turn on Keep Awake (indefinitely, 1 hour, or until a time) and the Mac does not sleep until it ends.
Screens: settings-keep-awake
Acceptance:
- [unit] The power assertion is created on start and released on end or quit.
- [manual] With its own menu bar icon, the icon fills while active.
Status: done

### S-062 Snap the front window with a shortcut
As the user, I press ⌃⌥ plus an arrow (or other keys) to move the front window to a half, third, maximize or center.
Screens: settings-windows
Acceptance:
- [unit] Frame math for halves, thirds, maximize and center on a screen with a menu bar and Dock is correct.
- [manual] Works in Safari, Finder and Xcode; asks for Accessibility when first used.
Status: done

### S-063 Copy text or a QR code from the screen
As the user, I press ⌃⇧2 (or Screenshots > Text), drag over text or a QR code, and the text or link is copied.
Screens: panel-screenshots
Acceptance:
- [self] Text drawn in an image is read; a QR code is read before any text.
- [manual] A toast says how many words were copied, or "No text found".
Status: done

### S-064 Remove tracking from copied links
As the user, links I copy lose utm_, fbclid and similar parameters before they are pasted or saved.
Screens: settings-clipboard
Acceptance:
- [unit] Tracking parameters are removed; other parameters stay; non-links are untouched.
- [snap] A switch on the Clipboard page turns it off.
Status: done

### S-065 Pin a screenshot to the screen
As the user, I choose Pin to Screen on the preview card or a recent screenshot, and it floats above other windows until I close it.
Acceptance:
- [manual] Drag to move, drag an edge to resize keeping its shape, Esc or right-click > Close to close, right-click > Copy.
Status: done

### S-070 Timer
As the user, I start a countdown (a preset or a typed length like 12, 90s, 1h30m) and see the time left in the menu bar; at zero I hear a chime and see a notification.
Status: done

### S-085 Not miss the end of a timer, and set any length
As the user, when time is up the chime repeats and a banner stays on screen until I click Done or add more time; and I can pick any hours, minutes and seconds without knowing what to type.
Acceptance:
- [unit] A length splits into hours, minutes and seconds.
- [self] Time up rings, shows the banner and says so in the menu bar; +1 min counts down again; Done stops the chime and closes the banner.
- [snap] panel-timer shows the Custom row; timer-alert shows the banner; panel-timer-ringing shows Done, +1 min and +5 min.
- [manual] The chime is heard on time with no Toolbelt window open; the banner's buttons work on the first click; typing in another app isn't interrupted.
UX:
- Flow: Timer -> preset, typed length or Custom -> Start -> banner at zero -> Done
- Surface: the shared panel and popover; a banner at the top of the screen under the mouse
- Words: "Time’s Up", "Custom", "Done"
Status: done

### S-086 Choose how I switch tools
As the user, I switch tools with a color tile per tool under the search field; or I choose in Settings the tool's name beside the search field, which opens a menu of every tool, or a column of tool icons down the left side.
Acceptance:
- [self] Color tiles are the starting choice.
- [snap] panel and popover shots show the tiles; panel-switcher-open shows every tool by name; panel-switcher-rail and popover-rail show the column; settings-appearance shows the choice.
- [manual] A click on a tool, or beside the menu, closes it; hovering a tile names it at once under the tile, over the list; hovering a rail icon names it in the footer; the choice survives a restart.
UX:
- Flow: click a tile, or in Title Menu the tool's name or ⌘T -> arrows or pointer -> ↩ or click; ⌘1 to ⌘9 and Tab always switch directly
- Surface: the shared panel and popover; Settings > Appearance
- Words: "Switch tools with", "Color Tiles", "Title Menu", "Side Rail"
Status: done

### S-087 See my Mac at a glance in Info, in the layout I like
As the user, I open Info on a card for each area, with its main value, and click one for its details; or I choose in Settings > Info tabs with a gauge and four cards, tabs that show their own values, or a simple list.
Acceptance:
- [self] The Overview Grid is the starting choice; opening Info starts on the grid and Battery; Escape goes back; the grid never asks for the public IP, and opening Network does; cards read their values and say when there are none; secret rows stay secret.
- [snap] panel-info-overview, panel-info-<tab>, panel-info-<layout>-<tab>, popover-info-<layout>-<tab>, popover-info-detail; settings-info shows the choice.
- [manual] Clicking a card opens it; clicking a stat card copies its value; ←, →, ↩ and Esc work on the grid; the choice survives a restart.
UX:
- Flow: Overview Grid: card or ←→ ↩ -> details -> ←→ another area, Esc or the back button -> grid. Search looks through all five areas from the grid.
- Surface: the shared panel and popover; Settings > Info
- States: a spinner on a card while it reads; "No Battery" on desktops; "Offline" on Network with no connection
- Words: "Layout", "Overview Grid", "Gauge Cards", "Glance Tabs", "Simple List", "Show All Details"
Status: done

### S-088 Focus and take breaks with Pomodoro
As the user, I start a focus session, see the time left in a ring and the menu bar, and when it ends I'm chimed and asked to start my break; every few rounds the break is longer.
Acceptance:
- [unit] Every fourth focus earns the long break; dots fill and start over; the ring's progress stays in range.
- [self] Start, pause, resume; the end of focus counts it, chimes and shows a banner; Later waits; breaks aren't counted; Skip doesn't count; a typed length starts focus; Reset; auto start skips the banner.
- [snap] panel-pomodoro, panel-pomodoro-running, pomodoro-alert, popover-pomodoro, settings-pomodoro.
- [manual] The chime is heard; the banner's buttons work on the first click; the count of today's sessions survives a restart.
UX:
- Flow: ↩ or Start Focus -> ring and menu bar count down -> chime and banner -> Start Break or Later -> ... ; ⌘→ Skip, ⌘R Reset
- Surface: the shared panel and popover, a banner at the top of the screen, Settings > Pomodoro
- Words: "Start Focus", "Start Break", "Focus Done", "Break Over", "Later"
Status: done

### S-089 See the month and my events in Calendar
As the user, I see the month with a dot on days with events, click a day for its events, see what's next with a countdown, join a call in one click, and search my events.
Acceptance:
- [unit] The grid starts on the calendar's first weekday, always six weeks; only real meeting hosts count as links; countdown words.
- [self] Sample events only; days and months move; Today comes back; the next event skips all-day ones; search.
- [snap] panel-calendar, panel-calendar-access, popover-calendar, settings-calendar.
- [manual] Allow Calendar Access asks once and shows real events; clicking an event opens it in Calendar; Join opens the call; a new event in Calendar appears by itself.
UX:
- Flow: arrows or click -> a day's events; ⌘←→ month; ↩ Today; type to search the coming year
- Surface: the shared panel and popover, Settings > Calendar. It only reads events.
- States: the month without access, beside "Allow Calendar Access"; "Open System Settings" when turned off; "No Events"; "No Results"
Status: done

### S-090 See and control the song in Now Playing
As the user, I see the song in Music or Spotify with its cover and time, play, pause, skip and drag through it; for other players, the buttons press my Mac's media keys.
Acceptance:
- [unit] Reads both players' script output, including comma decimals and Spotify's milliseconds; ignores non-tracks; spots refused permission; clock words.
- [self] A sample song only: pause holds the time, play moves it on and stops at the end, dragging moves it; the installed players' scripts compile.
- [snap] panel-nowPlaying, panel-nowPlaying-empty, popover-nowPlaying, settings-nowPlaying.
- [manual] With Music and with Spotify: asks for Automation once, shows the song and cover, follows a change of song by itself, each button works, a player not running isn't started.
UX:
- Flow: open while something plays -> ↩ play or pause, ←→ previous or next, drag the bar
- Surface: the shared panel and popover, Settings > Now Playing. Reads only while open.
- States: "Nothing Playing" with media key buttons and Open buttons; "Toolbelt Can't See Your Player" when Automation is off
Status: done

### S-071 Switch sound output
As the user, I pick speakers, headphones or AirPods from Sound, or mute, without opening Control Center.
Status: done

### S-072 Flip a system toggle
As the user, I switch Dark Mode, desktop icons or hidden files, lock the screen, sleep the display, start the screen saver, or empty the Trash after confirming.
Status: done

### S-073 Paste a snippet
As the user, I save text as a snippet with an optional keyword, find it by keyword, title or text with ⌃⌥S, and paste it with Return.
Status: done

### S-074 Mark up a screenshot
As the user, I open Markup from the preview or a recent screenshot, draw arrows, boxes, highlights, text and redactions, undo, copy, and save an annotated copy next to the original.
Status: done

### S-075 Change shortcuts
As the user, I record, clear or reset any Toolbelt shortcut on its tool's Settings page, and see a warning when two collide.
Status: done

### S-076 See CPU use and the apps using the most energy
As the user, I open System and see CPU load, memory, chip temperature, fans and battery, with the apps using the most energy below; I bring one to the front, quit it, or force quit it.
Acceptance:
- [unit] Helpers count toward their app; energy is averaged over three readings.
- [self] CPU is 0–100%, memory is below the total, apps are listed with helpers grouped.
- [snap] panel-system shows the gauge rows and "Using the Most Energy".
- [manual] Right-click > Quit quits the app; Force Quit… asks first.
UX:
- Flow: tool picker or ⌘N in the panel -> gauges and list fill within a second -> ↩ brings an app to the front, right-click to quit
- Surface: the shared panel and popover (a tool kept open beside the work); Force Quit uses an alert (destroys unsaved work)
- Words: "System", "Using the Most Energy", "Bring to Front", "Force Quit…", "Show CPU use next to the menu bar icon"
Status: done

### S-077 Capture a scrolling area
As the user, I press ⌃⇧6 (or Scrolling in Screenshots), drag over the part that scrolls, scroll down by hand, and press Return to get one tall screenshot.
Acceptance:
- [unit] Frames join by how far the content moved; fixed headers and footers appear once; a blinking cursor is "nothing moved".
- [self] Frames cut from a drawn page join back into the same page, top first.
- [snap] scrollbar shows "Scroll down slowly" with Cancel and Done; Screenshots shows a Scrolling tile.
- [manual] Scrolling a long page in Safari, a chat app and a code editor gives one clean image.
UX:
- Flow: ⌃⇧6 or Scrolling tile -> drag an area (Space: window, Return: screen) -> scroll down slowly -> Return or Done saves like any screenshot; Esc or Cancel stops without saving; ⌃⇧6 again also saves
- Surface: a bar under the area (a tool kept open beside the work), with a frame around the area
- States: "Scroll down slowly"; "2,480 px captured"; "Scroll back up a little" when a jump is too big to join; "Reached 30,000 px"
Status: done

### S-078 See details about this Mac in Info
As the user, I open Info and see Battery first, then switch to Storage, Hardware, Network or Developer with the tabs or ← and →.
Acceptance:
- [unit] Tool versions are read from their output; macOS names, durations, battery condition and Wi-Fi signal words are right.
- [self] Every tab reads offline; serial numbers are hidden; Developer finds Git with a version; no public IP lookup in tests.
- [snap] panel-info (Battery) and panel-info-<tab> for the other four.
- [manual] Clicking "Allow Location to show…" asks for Location and then shows the Wi-Fi name.
UX:
- Flow: tool picker -> Battery tab -> ←/→ or click a tab -> click a value to copy, eye to show a secret, ⌘R to read again, Copy All for the tab as text
- Surface: the shared panel and popover; tabs are a segmented control (a few related views of one thing)
- States: "Reading Developer…" while loading; "No Battery" on desktops; "No developer tools are installed."; "No Results" for a search
- Privacy: serials, MAC and public IP masked until shown; public IP from api.ipify.org only when Network opens; Location asked only on click
Status: done

### S-079 See yourself in Camera
As the user, I open Camera and see a live preview of my camera inside Toolbelt, mirrored like a mirror, without opening Photo Booth or FaceTime; I can switch cameras and take a photo.
Acceptance:
- [unit] The camera picked last time wins while connected, then the one macOS prefers, then the first.
- [self] Test runs never turn the camera on; a mirrored photo is flipped left to right.
- [snap] panel-camera shows the placeholder preview, the camera menu, Mirror and Take Photo.
- [manual] The green camera light goes out within a second of closing the popover or panel.
UX:
- Flow: tool picker or Camera's own menu bar icon -> preview starts -> M flips it, ↩ or Take Photo saves a photo (flash and sound) -> esc closes and the camera turns off
- Surface: the shared panel and popover; no search field, the title takes its place
- States: "Camera Access Off" with Open Privacy Settings; "No Camera" mentions Continuity Camera; "Unable to Start the Camera" with Try Again
- Privacy: the camera runs only while the window is on screen; asks for Camera on first open; snapshots and the self-test show a placeholder
Status: done

### S-080 Turn single apps up or down in Volume Mixer
As the user, I open Volume Mixer and see the output volume and every app playing sound, each with its own slider and mute button, so I can turn music down during a call without touching the call.
Acceptance:
- [unit] The slider's level is squared into gain; full volume and not muted means the app is left alone; arrow steps stay on tenths.
- [self] The output volume and the apps read; Toolbelt is not listed; test runs never reroute sound; Reset brings an app back to full.
- [snap] panel-mixer shows the output row and sample apps (one turned down, one muted and not playing).
- [manual] Turning Music to 20% is heard at once; quitting Toolbelt or turning Volume Mixer off brings it back to full; a saved volume applies when the app plays again with the window closed.
UX:
- Flow: tool picker -> Output row and Apps -> drag a slider or ←/→ on the chosen row, ↩ or the speaker to mute, right-click Reset to Full Volume
- Surface: the shared panel and popover; the search field filters apps
- States: "No Apps Playing Sound"; "Not playing" under an app that has a saved volume; "Set the volume on the device itself" for outputs without one; a note with Open Privacy Settings when System Audio Recording is off
- Permission: System Audio Recording is asked the first time an app is turned down, not before; apps at full volume never need it
Status: done

### S-081 Knock on the MacBook to run an action
As the user, I knock once, twice or three times on the palm rest, the lid or the desk, and Toolbelt plays or pauses music, takes a screenshot, or runs another action I chose.
Acceptance:
- [unit] One, two and three knocks are counted; typing, a slow bump, tilting the laptop, drumming and a light tap at low sensitivity are not knocks.
- [self] The motion sensor opens and reads about 800 times a second; test runs never listen.
- [snap] panel-knock shows the knock actions and the tuning card; settings-knock shows the same with the message switch.
- [manual] On this MacBook: two knocks play or pause music, typing does not trigger anything, and the meter jumps past the line on a knock.
UX:
- Flow: Settings > Knock on -> knock -> a message says "2 knocks: Play or Pause" -> change the action per count in the page or Settings
- Surface: the shared panel and popover (status, actions, meter, sensitivity) and Settings > Knock
- States: "No Motion Sensor" on Macs without one; "Knock Is Off"; the last knock or why a jolt was ignored ("Ignored: Typing")
- Power: reads only while Knock is on and the screen is awake; the meter updates only while its page shows
Status: done

### S-082 Knock on the left or right edge, with presets and rules per app
As the user, I switch Knock to Left and Right so each edge has its own one, two and three knocks; I pick from more actions (copy, paste, cut, undo, save, accept, dismiss, tabs, music, windows), fill all slots from a preset, and give apps like Cursor, Claude or my terminal their own knocks.
Acceptance:
- [unit] A knock's first sideways push gives its side; left then right soon after makes two groups; presets fill three or six slots; an app rule wins only for the slots it sets.
- [self] Every preset and suggested rule names real actions; a Cursor rule gives Accept on left 1 and leaves right 1 to the preset.
- [snap] panel-knock shows the layout switch and preset menu; settings-knock shows layout, slots, Preset, Apps and suggestions.
- [manual] On this MacBook: knocks near each edge of the palm rest read as that side (or do after Swap left and right); two knocks left pastes in TextEdit; a rule for Ghostty sends Return.
UX:
- Flow: Knock page or Settings > Knock -> Anywhere or Left and Right -> pick per slot, or Use a Preset -> Apps: Add a Rule for an App or Add a suggestion -> knock
- Words: "Accept (Return)", "Dismiss (Escape)", "Same as Everywhere", "Swap left and right", "Suggested for Your Apps"
- Permissions: key presses go through System Events (Automation, asked once), with Accessibility as the fallback
Status: done

### S-083 See another city's time in the menu bar
As the user, I add cities like New York or Tokyo to World Clock, see each one's time and how far it is from here, and choose one to show in the menu bar.
Acceptance:
- [unit] Search finds cities with or without spaces, including big cities with no time zone of their own; times follow daylight saving; the difference says ahead, behind, Tomorrow or Yesterday.
- [self] The first city added goes in the menu bar; another leaves it alone; choosing a city switches it; turning the tool off or removing the city clears it.
- [snap] panel-worldClock shows Your Cities and Add a City; settings-worldClock shows the city picker; menubar-worldClock shows the name and time beside the icon.
- [manual] The menu bar time changes on the minute, and is right after the Mac wakes from sleep; cities survive a restart.
UX:
- Flow: tool picker -> World Clock -> type a city -> ↩ adds it -> ↩ on a saved city shows or hides it in the menu bar, ⌘⌫ removes it
- Surface: the shared panel and popover; Settings > World Clock picks the city too
- Words: "Your Cities", "Add a City", "Tomorrow, +9h"
Status: done

### S-084 Compare times with flags, a slider, and my own order
As the user, I see each city's flag, its difference from my local time and its UTC offset under my own Local Time; I drag a slider to see what time it will be everywhere, with who is awake; I drag cities into my order; and I choose in Settings how the menu bar writes the city.
Acceptance:
- [unit] Every city in the catalog has a flag; differences and UTC offsets follow daylight saving; the slider lands on quarter hours and Today counts from here and now; the day and night band has no gaps; each menu bar style writes what its name says.
- [self] The real menu bar follows every style; dragging or Move Up and Down changes the order and stops at the ends; the arrow keys step the slider and stop a day out; the slider never changes the menu bar; the knob lines up with the day and night band from end to end.
- [snap] panel-worldClock shows Local Time, flags, tags and the slider; panel-worldClock-travel shows moved clocks and Reset; popover-worldClock fits the narrow width; menubar-worldClock-<style> shows each style; settings-worldClock shows both pickers.
- [snap] panel-worldClock shows the first city's day on the band; panel-worldClock-local shows Local Time chosen and "Your Day".
- [manual] Dragging a row moves it and not the window; dragging the slider moves every time at once; Reset and esc go back to now; reopening starts at now; clicking a city or Local Time changes the band, and hovering does not.
UX:
- Flow: World Clock -> Local Time on top, cities below, slider at the bottom -> click a city or Local Time, or ↑↓, to see that day on the band -> drag or ←→ to move time, Reset or esc to go back -> the menu bar button or ↩ shows a city in the menu bar -> drag a city or ⌘↑↓ to change the order -> Settings > World Clock > Show it as
- Words: "Local Time", "Today, +3h", "UTC-5", "Now", "+5h 15m from now", "Day in New York", "Your Day", "Work", "Morning, Evening", "Night", "Flag and Time", "City Above Time"
Status: done

### S-091 Write a quick note
As the user, I open Quick Note from anywhere with ⌃⌥N and start typing with no extra step; it saves as I type, I keep several notes, and I can copy or delete one, with Undo.
Acceptance:
- [unit] A note's title is its first line with something on it; blank is whitespace only; word counts.
- [unit] The list: pinned first, then newest; it holds still while a note is typed in, with new notes on top.
- [self] Real key presses in the panel: opens ready to type; nothing saved until the first character; Return, arrows and Tab stay in the text; ⌘N, ⌘[ ⌘], ⌘⇧C, ⌘⇧⌫ act; Undo restores; a note left empty is removed; esc closes and keeps the note; the list holds still while typing. A store from the previous version opens with its data intact (checked by hand on 2026-11-13: a store made by the previous release opened with every note, and gained the new columns).
- [snap] panel-quickNote, panel-quickNote-new, panel-quickNote-undo, popover-quickNote, settings-quickNote.
- [manual] ⌃⌥N from another app, then type at once; quit and reopen, and the text is still there; ⌘Z undoes typing but never crosses into another note.
- Saving: the words reach the note at once; the formatting and the write to disk follow half a second after typing stops, and always before switching notes and at quit. A failed save shows "Couldn’t Save the Note".
UX:
- Flow: ⌃⌥N -> type -> esc; click a note on the left or ⌘[ ⌘] to switch; ⌘N for a new one
- Surface: the shared panel and popover, Settings > Quick Note. Notes live in Toolbelt's database on this Mac.
- Words: "New Note", "Write something…", "Not saved until you type", "Deleted", "Undo", "12 words"
Status: done

### S-092 See my network speed and test it
As the user, I see my live download and upload speed with the last minute charted, can show them in the menu bar in MB/s or Mbps, and can run a speed test when I choose to.
Acceptance:
- [unit] Only Wi-Fi, Ethernet and cellular interfaces count; rates from counters, none when a counter goes back; speed words in both units; menu bar text keeps its width; the speed test's JSON, with warnings before it and without speeds.
- [self] This Mac's counters read and match netstat; the live loop reads while its window shows and stops once hidden; a counter going back holds the last speed; a minute of history; the menu bar setting and unit; a test run shows a sample result and goes nowhere; Stop ends a running command at once.
- [snap] panel-networkSpeed, -testing, -result, -failed, popover-networkSpeed, settings-networkSpeed.
- [manual] A big download moves the Download number and chart; the menu bar speed follows with the window closed; Test Speed finishes with believable numbers; Stop ends it; hovering a chart names that moment.
UX:
- Flow: open the tool -> speeds and charts at once -> ↩ or Test Speed -> result; Settings > Network Speed for the menu bar and the unit
- Surface: the shared panel and popover, the menu bar, Settings > Network Speed. Only the test goes online, and only when asked.
- States: "Checking…", "No Connection"; test idle, "Testing…", result, "The Test Didn't Finish"
Status: done

### S-093 Update Toolbelt without downloading it again
As the user, Toolbelt tells me when there's a new version, and one click installs it and relaunches, with my data and permissions kept.
Acceptance:
- [self] Test runs never check for updates; the version and the update settings read correctly.
- [snap] settings-settings shows the Updates section.
- [manual] An older copy finds a newer version, verifies its signature, installs it and relaunches; a copy with a bad signature is rejected.
UX:
- Flow: a window says what's new -> Install Update -> relaunch. Also Settings > Settings > Check for Updates… and the icon's menu.
- Surface: Sparkle's standard update window. It reads appcast.xml from the latest GitHub release.
- Words: "Check for Updates…", "Check for updates automatically"
Status: done

### S-094 See what each tool needs on my Mac
As the user, I open Settings > Compatibility and see my Mac and, for each tool, what it needs and whether it's ready here.
Acceptance:
- [unit] Knock is unavailable with no motion sensor; Camera, System and Info are limited by missing hardware; everything else is ready; every tool has a requirement.
- [self] This Mac's Knock status matches the sensor.
- [snap] settings-compatibility and settings-knock, on this Mac and with APP_SIMULATE_MAC=desktop: Knock reads as off and its switch can't be changed.
UX:
- Flow: Settings > Compatibility; a tool's own page also says what's missing and turns its switch off if it can't work.
- Surface: one grouped Form. Status always has words beside its color.
- Words: "Ready", "Limited", "Not on This Mac"
Status: done

### S-095 Find an app when I mistype its name
As the user, I type "safsri" or "tlegeram" in the Launcher and still get Safari or Telegram, below anything that matches exactly.
Acceptance:
- [unit] One wrong, missing, extra or swapped letter is forgiven from 4 letters, two from 8; 3 letters stay exact; a typo ranks below any in-order match.
- [self] "safsri" finds Safari first among this Mac's apps.
- [snap] The Launcher's tile shows a grid of apps instead of a magnifying glass.
UX:
- Flow: type in the Launcher; Return opens the top result.
- Surface: the Launcher list, unchanged. World Clock's city search gets the same forgiveness.
- Words: none new.
Status: done

### S-096 Rest my eyes without breaks interrupting calls or videos
As the user, after a stretch of screen time Toolbelt covers the screen and asks me to look away for a few seconds, with a longer break every few, and it waits while I'm in a call, watching a video, recording, in full screen or in an app I choose.
Acceptance:
- [unit] Every nth break is long; hours can run past midnight and skip weekends; only chosen pause reasons count; a minute idle holds the count and 3 minutes away resets it; Relaxed skips at once, Balanced after 5 seconds, Strict never; snoozes run out.
- [self] Screen time brings a break that covers every screen; Balanced can't skip at once and Relaxed can; a snooze ends the break and uses one up; idle and a pause hold the count; time away resets it; a chosen app in front makes breaks wait; turning off clears everything.
- [snap] panel-breaks-off/on/waiting, breaks-warning, breaks-screen and breaks-screen-skip, popover-breaks, settings-breaks with its middle and bottom.
- [manual] A real call (microphone or camera on) and a playing video make breaks wait; Esc twice skips when allowed.
UX:
- Flow: Breaks tool -> Turn On Breaks. A banner warns before a break (Start Now, +1 Min, +5 Min), then the break screen counts down. Break Now, Pause 1 Hour and Resume in the tool, the icon's right-click menu and a shortcut you choose.
- Surface: a blurred full-screen panel on every display that takes the keyboard without activating Toolbelt; Settings > Breaks for the schedule, long breaks, skipping, what to wait for, hours and more.
- Words: "Rest Your Eyes", "Time for a Longer Break", "Break Now", "Pause 1 Hour", "Wait While I’m…"
Status: done

## Later

- Snippets: saved text with a keyword.
- GIF export (V2 research). Scrolling capture that scrolls for you (needs Accessibility).
- Window switcher, command palette. Fan control (needs a root helper).
- Knock: sounds on a knock, custom key shortcuts, Shortcuts app actions.
- Launcher search for files, system commands, and the web.
- Copied Finder files in clipboard history.
- iCloud sync between Macs.

## Dropped

- Accounts and sign-in: one user, local data.
- Sharing clips with other people.
- Analytics and crash reporting services.
- Onboarding tour: the permission sheet in S-012 explains the one thing that needs explaining.
- Upgrade prompts and paid tiers.

### S-097 Format a note
As the user, I make words bold, italic, underlined or struck through, turn a line into a title, heading, subheading or monospaced text, and make bulleted, dashed and numbered lists and block quotes, from the Aa menu or the same shortcuts as Notes.
Acceptance:
- [unit] "* " starts a bulleted list, "- " a dashed one, "1. " a numbered one; numbered items count from 1 and restart after any other line; the plain-text copy has its markers ("• eggs", "1. first").
- [self] Real key presses in the panel: ⌘B bolds only the selection, and the bold is saved and comes back with the note; ⌘Z undoes it; ⌘I, ⇧⌘X, ⇧⌘T, ⇧⌘B, ⌘' act; ⇧⌘7 starts a list on an empty line and Return carries it on; Tab and ⇧Tab indent and outdent an item; Return on an empty item ends the list; typing "- " starts a dashed list; ⇧⌘C copies a numbered list with its numbers; a note from before formatting opens as its plain text.
- [snap] panel-quickNote-formatted, quickNote-format (the Aa menu).
- [manual] Paste from Safari or Pages keeps bold, italic and lists but takes the note's own font and color; copying into Notes or Mail keeps the formatting and reads right in dark mode.
UX:
- Flow: select words -> ⌘B, or Aa -> Bold; on any line, Aa -> Title / Heading / Subheading / Body / Monostyled / Bulleted, Dashed or Numbered List / Block Quote; choosing what's already on turns it off
- Surface: the Aa button in Quick Note's footer opens a popover; its rows show their shortcut and a check for what the cursor is on.
- Words: "Format", "Title", "Heading", "Subheading", "Body", "Monostyled", "Bulleted List", "Dashed List", "Numbered List", "Block Quote"
Status: done

### S-098 Find and pin notes
As the user, I search my notes with ⌘F and find one by any word in it, or by its title even with a typo, and pin the notes I keep coming back to so they stay at the top.
Acceptance:
- [unit] Search matches every word anywhere in the note, ignoring case and accents, or the title with a typo; nothing for a word that isn't there.
- [self] ⌘F puts the cursor in the search field; a word in the body finds the note; a typo in the title finds it; esc clears the search and leaves the panel open; ⇧⌘P pins the note to the top and again unpins it; Undo after a delete brings a pinned note back pinned.
- [snap] panel-quickNote-search, panel-quickNote-noresults, and the Pinned section in panel-quickNote.
UX:
- Flow: ⌘F -> type -> ↩ opens the first match -> esc clears; right-click a note -> Pin, or ⇧⌘P, or the pin button in the footer
- Surface: a search field under New Note; a "Pinned" section above "Notes"; ContentUnavailableView when nothing matches.
- Words: "Search", "Pinned", "Notes", "Pin", "Unpin", "Pinned", "Unpinned"
Status: done

### S-099 Note who I know in each city
As the user, I add a short note to each city in World Clock, like the name of the person who lives there, and see it in small text beside the city, along with the name of its time zone (EST, PST, EAT), so three cities in one country are easy to tell apart.
Acceptance:
- [unit] Zone names: EST in winter and EDT in summer for New York, GMT and BST for London, CEST for Berlin in summer, EAT for Addis Ababa, IST for Kolkata (also under its old name Asia/Calcutta), and none for a zone with no well-known name; the tag reads "EST · UTC-5". Search finds a saved city by its name with a typo, or by every word in its note, ignoring case and accents.
- [self] Real key presses and clicks: ⌘E opens the note in the top field; ↩ keeps it without toggling the menu bar; esc leaves it as it was and keeps the panel open; Add Note… puts the cursor in the field even after the focus went elsewhere, and a click in it does too; an empty note is removed; search finds a city by its note; removing a city removes its note; Settings lists each city with its note, a click there puts the cursor in it, and ↩ saves it; New York shows EST or EDT and Addis Ababa EAT.
- [snap] panel-worldClock (notes and zone names), panel-worldClock-note (writing in the top field), settings-worldClock (the city list).
- [manual] Right-click a city > Add Note… and Edit Note…; click a note to edit it; quit and reopen, and the notes are still there.
UX:
- Flow: choose a city -> ⌘E, right-click > Add Note…, or click its note -> the top field becomes "Note for <city>" -> type -> ↩ or Save keeps it, esc or Cancel leaves it; clear the text to remove the note. Or Settings > World Clock > Your Cities: type in a city's note field, ↩ or click away saves.
- Surface: the note sits after the city's name in caption text and is cut short with "…" (hover shows all of it); while it's written, the row shows the text as it's typed. Writing happens in the panel's top field, not in the row: a field inside a draggable, clickable row lost clicks and focus. The grey tag under each city and Local Time reads "EST · UTC-5". Settings > World Clock lists the cities with a note field and Remove each. Notes are saved in UserDefaults (worldClock.notes), next to the cities, on this Mac only.
- Words: "Add Note…", "Edit Note…", "Note, like who lives here", "⌘E Note", "↩ Keep the Note", "esc Leave It as It Was", "An empty note is removed"
Status: done

### S-100 Open just my clipboard, in calm colors
As the user, I press the Clipboard shortcut and see only my clips on a solid background, with a back arrow to every tool, and I can make the tool icons quiet instead of colorful.
Acceptance:
- [self] The Clipboard shortcut opens Clipboard alone; ⌘[ goes back to the Launcher with the tool switcher; the Launcher shortcut keeps the switcher; pressing it again closes the panel; tool icons start Quiet.
- [snap] panel-solo-clipboard (no tool tiles, back arrow, solid background), panel-colors-colorful, -accent, -quiet.
- [manual] ⇧⌘V over a busy window: nothing shows through; click the back arrow; Settings > Appearance > Tool colors changes the tiles at once.
UX:
- Flow: ⇧⌘V -> clips only -> ← or ⌘[ -> every tool. Snippets, Quick Note and a tool chosen from the menu bar menu open alone too; ⌥Space opens the whole panel.
- Surface: the panel uses the window background with a thin border, not glass. Tool colors: Quiet (gray, the open tool in the accent), Accent (all in the accent), Colorful (each tool its own color). They apply to tiles, Title Menu and Side Rail; Settings keeps its colored icons.
- Words: "Back to all tools (⌘[)", "Tool colors", "Quiet", "Accent", "Colorful"
Status: done

### S-101 See the Ethiopian date and holidays
As the user, I open Ethiopian Calendar and see the Ethiopian month with the Gregorian day under each date, the days offices close, and any date I type converted to the other calendar.
Acceptance:
- [unit] Fasika for known years; Pagume 6 before a year that starts on September 12; every public holiday of 2016 E.C. on its day; typed dates in English, Amharic and Gregorian; days that don't exist are refused.
- [self] Opens on today; the grid is the Ethiopian month; 13 months make a year; the next six holidays in order; Genna on January 7; a typed date converts.
- [snap] panel-ethiopianCalendar, popover-ethiopianCalendar, settings-ethiopianCalendar.
- [manual] Click a date line to copy it; click a holiday to see its day; type "Tir 11" and press ↩.
UX:
- Flow: arrows or click -> a day in Ethiopian, Amharic and Gregorian; ⌘←→ month; ↩ Today; type a date -> it in both calendars -> ↩ shows it in the month.
- Surface: its own tool in the panel and popover, Settings > Ethiopian Calendar. A dot marks holidays. Only public holidays when offices close: Enkutatash, Meskel, Genna, Timket, Adwa, Siklet, Fasika, Labour Day, Patriots' Victory Day, Derg Downfall Day, Eid al-Fitr, Eid al-Adha, Mawlid. The three that follow the moon say "Expected".
- States: "Not a Date" for a typed text that isn't a real day.
- Words: "Public Holidays", "Show in Month", "Expected", "Type a Date, Like Tir 11 or Jan 7"
Status: done
