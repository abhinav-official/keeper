# v0.3.2 evidence, owl outside mini window

RA first pass: 75 / 66, fix-first. Gaps: boundary clicks, contrast,
VoiceOver. Fixes below close the gaps. Tests 258 pass, full suite.

## Boundary clicks

Design: owl outside chat window, window invisible. Panel background
capture alpha 0.01 defines the frame shape. Chat column shade 0.15.
Owl area transparent, still inside the frame.

| Case | Proof |
|---|---|
| Corners and edges | `testBoundaryHitTestEdgesOwlGapAndOutside`: hit test owns all four corners, top and left edge strips |
| Owl column, owl-to-chat gap | Same test: points (30,30) and (62,200) hit Keeper |
| One point outside frame | Same test: hit test nil on all four sides, app behind gets the click |
| Gap click chaining | `testGapClicksSwallowedNotForwarded`: spy next responder receives 0 mouseDown, mouseUp, rightMouseDown from hosting view and panel |
| Gap scroll chaining | `testScrollInPanelGapsSwallowedNotForwarded`: spy receives 0 scroll events |
| First click | `acceptsFirstMouse` true, asserted in boundary test |

Controls SwiftUI hit-tests first still receive clicks. Only unowned
pixels reach the swallow overrides.

Live Chrome was not driven. Routing proof is unit level plus capture
alpha shape. Owner manual check: click and scroll in the owl gap,
Chrome stays; click and scroll outside the frame, Chrome moves.

## Contrast

Text never sits on the 0.15 shade alone. Top pill, cards, input,
notice, and status sit on control background at 0.94 opacity over
the shade. Citation chips sit at 0.82 over the keeper card.

`testFloatingCardTextPassesAAWorstBackdrop` composites shade, card,
and text over pure black and pure white backdrops, both appearances,
with system colors measured on this Mac. All pass AA 4.5:1.

| Text | Light, black backdrop | Light, white | Dark, black | Dark, white |
|---|---:|---:|---:|---:|
| Primary, alpha 0.847 | 13.7:1 | 14.9:1 | 12.4:1 | 10.8:1 |
| Secondary, alpha 0.65 | 6.7:1 | 7.0:1 | 7.8:1 | 7.0:1 |
| Citation primary on chip | 14.7:1 | 14.9:1 | 12.3:1 | 12.0:1 |

Fix in this pass: system secondary text, black alpha 0.50 in light,
measured 3.9:1 on the card, under AA. Floating secondary text now
uses `KeeperTheme.secondaryText`, alpha 0.65 both appearances.
Non-normal keeper messages in the mini panel use primary text.

Screenshots over busy text backdrop, verified visually, owl outside
the chat column, no visible window box:
`docs/design/shots/v032/v032-mini-light.png`,
`docs/design/shots/v032/v032-mini-dark.png`.

## VoiceOver

`testVoiceOverTreeHasControlsNoOwl` reads the live panel
accessibility tree. Labels present: Settings, Open full window.
No owl element: the owl is decoration, `accessibilityHidden(true)`,
outside the window and out of the tree.

| Control | Label | Hint |
|---|---|---|
| Settings | Settings | Opens Keeper settings |
| Open full window | Open full window | Expands the mini panel to the full window |
| Ask | Ask | Sends the question. Command Return also sends. |
| Citation chip | Opens cited record path | Opens the cited record |
| Owl | Hidden | Decoration only |
| Escape | Panel can become key | `cancelOperation` hides panel |

## Tests

258 pass, full suite, exit 0. Five new tests: boundary hit test,
gap click spy, VoiceOver tree, worst-backdrop contrast, v0.3.2
screenshot render.
