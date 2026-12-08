# Native UI and UX consistency · 8 December 2026

Reviewed the macOS app on macOS 27.2.1. The source review covered Workbench navigation, shared sheets and feedback, Homebrew, Settings, link routing, and file, text and media tools. Focused live checks used the installed Release in dark appearance.

## Findings and changes

| Area | Finding | Change |
| --- | --- | --- |
| Homebrew navigation | The search field changed width across tabs, and Apps kept its installed heading during search. | Apps and Packages share one header, aligned search and source controls, and filtered counts. Each keeps its own query and filter. |
| App rows | Only the trailing icon opened a review. The accessibility action suggested immediate adoption. | The whole eligible row opens a review. Managed rows open package details. The action names the review and exposes the version and source. Other apps remain informational. |
| Details and adoption | A cask could open at different sizes depending on the starting tab. The adoption review had excess space and implied that an app version and a cask version use the same numbering. | Both tabs use the same sheet dimensions. Adoption identifies each version separately, keeps the permission shortcut visible and requires confirmation. |
| Homebrew feedback | Failure views exposed different amounts of technical text, and a failed app scan could leave old rows without explanation. | Failure views share an expandable details section. A failed scan explains the retained list, blocks adoption and offers Retry. Maintenance places the primary update command after the secondary check. |
| Dialogs and validation | Some titles used a fixed font. Several forms used plain red text or kept a warning after the input changed. | Shared headings use system typography and a heading trait. Inline errors include a warning symbol and selectable text. Link, template, preset and rule editors clear stale validation when edited. |
| Copy As | A clipboard error suggested retrying while the Copy button stayed disabled. | A valid preview remains copyable after a failed write. Empty content cannot be copied. |

## Checks

- In Apps, Command-F found a managed app. Activating its row opened the same package details, version panel, Homepage link and Done control as Packages. Escape preserved the search. Show All Apps restored the full list after an empty search. Opening an eligible row and cancelling left the app unmanaged.
- In Packages, choosing Casks retained the query. Shift-Command-F moved focus to the sidebar. The query and filter survived a Settings visit.
- Checked the Text Cleanup heading and actions, Settings navigation and the link tester. Invalid input produced a warning. Correcting the test link showed the local routing result without launching the destination.
- Reproduced a stale warning in Open a Link Once. In the final installed build, changing the invalid input to a valid URL cleared the warning immediately and left Choose App available. Cancelled without opening the URL. Verified the App version and Cask version labels and cancelled the adoption review.
- Hosted tests compare the actual search field and pop-up frames at 520 × 360 pt for all app sources and package types. They also compare cask sheet sizes. The clipboard retry check uses a private pasteboard.

Debug and Release builds passed, along with 274 core tests, 78 hosted tests and the repository design, portability and README checks. The installed app passed strict code signature verification for the local ad-hoc build.

The review did not exercise every tool or error state interactively. Spoken VoiceOver, other languages, light appearance and the complete accessibility settings matrix remain unverified in this pass. No package installation, removal, update or adoption was performed during this audit.
