# D-012: Chat surface, Siri form

Status: Locked
Date: 12 Dec 2026
Locked by: Abhinav, by tap, after scoring

## Question

What form does the chat take? D-010 locked a floating panel under the owl, one conversation, no history view. At the first live demo on 12 Dec 2026 Abhinav set a new direction: the chat must not sit static in the menu bar. It must work like Siri. A full view holds history and chat. A menu bar click opens a floating chat at the bottom corner. Inspiration: MacPaw Eney. A native Settings window holds the settings. The whole app follows the Apple design system, totally native, in a blue gradient product colour from classic Facebook blue.

## Diagram

```mermaid
flowchart TD
    O[Owl in menu bar] -->|click| F[Floating chat, bottom corner]
    O -->|open app| W[Full window: history and chat]
    F -->|expand| W
    W --> S[Settings window]
    F --> E[One chat engine, one state]
    W --> E
    S --> E
```

## Options

- A. Siri form: menu bar click opens a floating chat at the bottom corner. A full window holds history and chat. A native Settings window holds permission, folders, cannot-see list, and BYOK.
- B. D-010 form: floating panel under the owl only, one conversation, no history view, settings as a sheet in the panel.
- C. Full window only: menu bar click opens the main window. No floating chat.
- D. Floating bottom corner chat only, history inside an expandable float. No full window. Native Settings window.

## Scores

Five brains answered: three internal agents, Gemini, Grok. ChatGPT refused uploads on its free limit and gave no scores. Eight criteria, 0 to 10 each, total out of 80. Grand means:

| Option | Mean | Picks |
|---|---:|---:|
| A. Siri form | 69.0 | 5 of 5 |
| D. Floating only | 61.8 | 0 |
| C. Full window only | 58.8 | 0 |
| B. Panel under owl | 56.2 | 0 |

## Choice

Option A. This decision revises D-010. The resizable panel under the owl is replaced by the floating corner chat plus the full window. Citation chips from D-010 stand in both chat surfaces.

## Rules

1. A click on the owl opens the floating message surface at the bottom corner of the screen, Siri and Eney form. It is not a chat box. The surface is transparent: a native message box floats over the desktop, and each message floats as its own card on a soft system material, with no window chrome. The input is a floating pill. It closes on Escape or click away. A question in flight is not lost.
2. A full window holds conversation history and chat, with a sidebar of past conversations. The floating chat can expand into the full window.
3. A native Settings window holds permission state, watched folders, pause switches, the exclude list, the What Keeper cannot see list, and BYOK. No settings sheet in the chat.
4. All three surfaces share one chat engine and one state. No surface holds its own copy of the conversation.
5. The app follows the Apple design system: native controls only, system materials and vibrancy, SF type scale, HIG spacing, toolbar and sidebar forms, dark mode, Reduce Motion.
6. Product colour is a blue gradient from classic Facebook blue. It carries the owl, the accent, and the send action.
7. Keeper installs into /Applications. Full Disk Access sticks to the stable installed app, never to a build folder.
8. Keeper is a Dock app and a menu bar app at once. On launch the owl stands in the menu bar and the icon stands in the Dock. A Dock click opens the full window. A menu bar click opens the floating message surface. Closing the full window leaves both standing.

## Limits

- Three surfaces cost the most build and test work. One shared state holds the risk down.
- History needs stored conversations in the one SQLite file, added by migration.
