# v0.3.1 evidence, mini panel shade and scroll capture

RA first pass: 82 / 64, fix-first. Fixes below close the gaps.

## Scroll, inside swallow, outside untouched

| Case | Proof |
|---|---|
| Cursor in gap between cards | Shade alpha 0.15 inside rounded shape, hit test owns gaps (`testPanelOwnsHitTestInGaps`), scroll stops at hosting view and panel |
| Scroll forwarded behind | `testScrollInPanelGapsSwallowedNotForwarded`: spy next responder receives 0 scroll events from hosting view and panel. Removing either override forwards to the spy and fails the test |
| Cursor outside panel | `testOutsidePanelNotCaptured`: hit test nil outside bounds, Keeper captures nothing, Chrome scrolls normally |
| Clear corners | Outside the rounded visible shape, pass through is correct |
| Message list scroll | SwiftUI ScrollView receives scroll first on the list; only gap scroll reaches the swallow overrides |

Live Chrome was not driven for this proof; routing proof is unit level
plus alpha shape. Owner manual check: scroll in a gap, Chrome stays;
scroll outside panel, Chrome moves.

## Shade

Single 0.15 shade, owner range 0.1 to 0.2. First cut stacked panel,
layer, and SwiftUI shades to about 0.39; panel and layer are clear now.
Hosting layer masks to corner radius 20, no square shade corners.

## Contrast

Top pill, cards, input, notice, and status sit on control background at
0.94 opacity, primary text. Backdrop behind the shade cannot drop their
contrast. `testPrimaryTextOnMaterialPillPassesAA` guards primary on light
and dark surfaces at 4.5:1 or better. Screenshots over busy text backdrop:
`docs/design/shots/v031/v031-mini-light.png`,
`docs/design/shots/v031/v031-mini-dark.png`, verified visually.

## Keyboard and VoiceOver

| Control | Keyboard | VoiceOver |
|---|---|---|
| Ask | Return submits, Command Return sends | Label Ask, hint sends question |
| Settings | Button focusable in panel | Label Settings, hint opens settings |
| Open full window | Button focusable in panel | Label Open full window, hint expands panel |
| Citation chip | Button | Label opens cited record, hint present |
| Escape | `cancelOperation` hides panel, `testPanelKeyboardEscapeAndKey` | Panel can become key |

## Tests

253 pass, full suite. First run S16 retrieval flake 31/32, known flake,
pass on rerun. Four new tests: scroll swallow spy, outside not captured,
keyboard escape and key, material pill contrast.
