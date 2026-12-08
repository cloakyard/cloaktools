# Native dialog scrolling audit

Reviewed the native app on 9 December 2026. The source inventory covered 30 SwiftUI sheet presentations and 47 uses of the shared dialog footer across 40 files. Several entry points share the same view. The counts describe source locations, not individual runtime checks.

## Layout decisions

| Area | Stays visible | Scrolls when needed |
| --- | --- | --- |
| Adopt | App identity and path, cask selector, View Cask, versions, activity and actions | Description, permission guidance and expanded Homebrew output |
| Package details, including Storage | Package identity, Homepage when available, versions and footer | Summary, installer guidance, installation information, dependents and diagnostics |
| Guided package decisions and Security | Decision or report title, version change or coverage summary, activity and footer | Explanation, failure details or advisory findings |
| Cleanup, Storage, dependency review, update receipt and Brewfile review | Summary and actions | File output or native results list |
| Copy As, From Clipboard and PDF assembly | Format or name, preview context, relevant destination and actions | Text preview or ordered source list, with no outer scrolling form |
| Subtitles | Original player, caption language controls and actions | Setup options or caption rows. Language search stays above the language list |
| Routing rules and folder presets | Identity, destination, matching mode, Add Condition, validation and actions | Conditions and tips or contextual template options |
| Destination editor, link tester, link chooser, template and pipeline editors | Header and principal choices or inputs | App choices, test result, template preview or steps |
| New file, conversion, image fit, export media and default link apps | Heading, actions and applicable destination or status | Related form content stays together so previews, optional choices and restore warnings fit compact windows |
| File sets, file lists, folder and PDF reviews, optimization, QR codes, rename and text tools | Review context and actions | Existing lists, comparison views, editors or previews |
| Welcome, one-time links, short naming and save sheets | Content-sized forms with the shared footer | No extra scrolling container for short forms |

System alerts, authorization prompts and file pickers keep their native layout. The new shared details area uses system scrolling with bounce limited to overflowing content. An expanded Homebrew log inside that area uses the same scroll surface.

## Verification

The hosted adoption test compares a one-sentence description with a repeated long description and helper guidance. It measures the native scroll viewport, checks space above and below it and verifies that only the long document overflows. The package sizing test checks the shared cask sheet from both browsers.

In the installed app, inspected Adopt with a helper-file notice, a cask with a one-line description and a formula with five dependent packages. Expanded and scrolled to the last dependent. The heading, Homepage link, version comparison and Done stayed in place. Escape dismissed the sheets. No adoption or package change was performed.

The first routing editor inspection exposed a moving card edge and matching control. The revised conditions card keeps the border, All/Any control and Add Condition in place and scrolls the new condition into view. Verified by adding a second condition in the installed Release build, then cancelling and confirming no rule was saved.

The hosted suite also verified a compact guided decision and a long explanation, and measured the single Copy As preview viewport at the minimum and default window sizes. Native Debug and Release builds, 83 hosted tests, 278 core tests and the Air contract, portability and README checks passed.

Source review covers the other rows in the inventory. Full runtime coverage of every dialog, dark appearance, localization, VoiceOver and live failure or authorization flows remains open. The local installation is ad-hoc signed.
