# Keeper M2 UI spec, thresholds

RA: ChatGPT 86, Gemini 69. Fix applied: every claim below has a number,
a named surface, and a test or screenshot check. No vague polish.

## Contrast, WCAG AA, both appearances

| Pair | Before | After | Threshold |
|---|---:|---:|---:|
| Accent text, light on white | 6.76 | 6.76 | >= 4.5 |
| Accent text, dark on #1C1C1F | 2.52 | 6.83 | >= 4.5 |
| Warning text, light on white | 2.20 | 5.02 | >= 4.5 |
| Warning text, dark on #1C1C1F | 7.73 | 8.27 | >= 4.5 |
| White on accentLift, user bubble | 5.04 | 5.04 | >= 4.5 |
| White on accentSolid, user bubble | 6.76 | 6.76 | >= 4.5 |

Rule: tint and warning are adaptive. Solid brand blue stays for fills.
System orange never carries text. Status is icon plus words, never
colour alone. Ratios are unit-tested in KeeperThemeTests.

## Parity, mini and full

Same empty text, banner, answering row, notice, citation chips,
user bubble gradient with white text, send button gradient.
Full window no longer uses system accent for the user bubble.

## Targets and keyboard

- Icon buttons and citation chips: minimum 28pt hit height.
- Return sends. Command Return sends from either surface.
- Command N: new conversation in the full window.
- Focus ring: 2pt accent stroke on the mini input pill when focused.
- Question field takes focus on open and after Ask a question.

## VoiceOver

- Every icon button: label. Ask and citation: label plus hint.
- API key field: label API key, hint stored in Keychain.
- Banner is one contained element, warning icon plus words.

## Destructive actions

Remove folder, remove exclusion, remove API key, delete conversation:
each asks first, names the effect, Cancel is present.
Save key disabled while the draft is empty.
Remove key disabled while no key is saved.

## Permission and BYOK

Permission view uses the adaptive tint, picked paths truncate in the
middle with full path on hover. BYOK disclosure, I understand, and
Turn BYOK on keep their order in both settings surfaces. The key is
a SecureField, saved to Keychain, draft cleared on save, never shown.

## Gate

Tests pass, count reported. Screenshots: mini, full, settings,
permission, light and dark where the surface supports it, from the
built app on the M1. Release v0.3.0 prerelease, title v0.3.0 only.
