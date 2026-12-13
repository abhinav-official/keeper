# S16 to S19: answer quality, window model, theme, beta

Status: Locked by Abhinav, 13 Dec 2026. Source: his nine points of 13 Dec 2026.

## Diagnosis

| Point | Expected root cause |
|---|---|
| Chat goes to retry often | Citation validator rejects good answers, or retrieval misses and the model answers past its records. Measure before fix |
| Retry appends a new message | Retry creates a new turn instead of re-running the same turn in place |
| Clicks pass through mini window | Transparent panel ignores mouse events outside its cards. The panel must own its full frame |
| App reads grey | Blue gradient stands on accents only. No theme tokens carry it through surfaces |
| Eney look missing | No owl character stands beside the floating messages |
| Sidebar collapse button | NavigationSplitView default. Settings form fixes the sidebar, no toggle |

## Cards

| Card | Work | Proof gate |
|---|---|---|
| S16 Answer quality | Eval harness first: 30 golden questions in plain general English, scored on retrieval hit, citation truth, answer read quality. Fix the top failure class: retrieval, chunking, prompt, or validator. Retry re-runs in place, same card, no new message. Answers readable: short paragraphs, no raw cite markers, chips carry proof | Eval score before and after in a table. Retry rate on the golden set |
| S17 Window model | One window, two forms: full and mini, switch both ways, state kept. Mini transparent and owns its clicks. Owl character beside floating messages, Eney form, blue gradient | Click-through proof. Switch keeps conversation |
| S18 Theme and polish | Theme tokens from icon gradient through every surface. Fixed glass sidebar like macOS Settings, no collapse button. Native buttons and popup menus. Header clip fixed | Shots of every surface, light and dark, beside Eney reference |
| S19 Beta launch | GitHub release, signed build, plain install notes, README with shots and honest limits, Product Hunt draft. Beta label until S11 passes clean | Release live, PH draft ready for Abhinav tap |

## Rules

1. Eval before fix. No RAG change lands without before and after score.
2. One card in Doing. Screenshot proof on every surface change.
3. S11 manual check runs after S18, on the themed build.
4. Beta ships at level B, stated plainly. Entitlement call stays with Abhinav, does not block beta.
