# TinyDictate design system

Minimal, dark, a little glass. Glass should be felt, not shown off. Tokens live in
`Sources/TinyDictateApp/Views/Theme.swift`.

## Dark only
The app is always dark: `NSApp.appearance = .darkAqua` covers AppKit panels and alerts, and every scene uses
`darkAppearance()`. There is no light palette; do not add one or read `colorScheme`.

## Colour
| Token | Value | Use |
|---|---|---|
| accent | `#3DD6F5` | Record button, selection, caret, level meter, drop zone icon, toggles |
| onAccent | `#04232B` | Text and icons on an accent fill |
| background | `#0E1013` | Window and settings |
| sidebar | `#0B0D10` | History column |
| stroke | white 10 % | Hairlines |
| fill | white 7 % | Pressed quiet button |
| danger | `#FF6B6B` | Errors |
| warning | `#F5B54A` | Permission needed |
| success | `#5BD99A` | Hotkey active |

Text uses the system `.primary` and `.secondary` styles.

## Material
`.ultraThinMaterial` only on: cards (status, onboarding, popover transcript, drop zone), the window toolbar
and the popover panel. Never on the transcript of the main window, the sidebar or behind body text elsewhere.
The menu bar window keeps the system's own material.

## Type (SF, system text styles)
| Role | Style |
|---|---|
| Onboarding title | `title2` semibold |
| Drop zone title | `title3` medium (compact: `callout`) |
| Transcript | system size + 2, line spacing 3 |
| Body and buttons | `body` (accent button: semibold) |
| Language pill, hints | `callout` |
| Counts, dates, detected language | `caption` (digits monospaced) |

## Space, shape, line
- Spacing: 4, 8, 12, 16, 24, 32 (`xxs` to `xl`).
- Corner radius: 6 control, 10 card, 14 drop zone and popover panel; capsule for pills and the accent button.
- Stroke: 1 pt. The drop zone is dashed. No shadows except the system's window shadow.

## Components
- **Window:** unified toolbar (history, language pill, record, open, pin, settings). The transcript is the
  hero; an action bar with counts sits under a hairline. History is a 220 pt column, hidden by default.
- **Popover:** 340 pt wide. Language pill and record on one row, transcript card (150 pt), file and copy,
  then window and quit. The same view fills the floating panel used by the hotkey and menu bar file drops.
- **Settings:** grouped `Form`, 500 × 600, on the background colour.
- **Onboarding:** one centred card with a single accent button.
- **Drop zone:** only while the transcript is empty and idle; never blocks typing or clicks. While a file is
  dragged over the window, an accent dashed outline appears.
- **Level meter:** five 3 pt accent capsules, 3 to 18 pt tall.
- **Language pill:** Auto / EN / FA; the selected segment is accent text on 16 % accent. No outline in the
  toolbar, where the system draws one.

## Right to left
Direction follows the text, not the app language. The editor sets it per paragraph; history rows set
`layoutDirection` from `TextDirection.isRightToLeft`. Any new view that shows transcript text must do the same.
Interface text is English and stays left to right.

## Accessibility
Icon-only controls have a label. Interactive views have a fixed `area.element` identifier.

## Do
- Use the tokens. Give each surface one accent button at most.
- Leave space empty rather than adding boxes.

## Don't
- Gradients, glows, drop shadows, second accent colours.
- Material on material, or borders around borders.
- Hard-coded left/right alignment for transcript text.
