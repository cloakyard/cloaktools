# Homebrew maintenance

Verified the development build on Apple silicon with macOS 27.2.1, Xcode 27.2 and Homebrew 7.0.19 on 4 December 2026.

The Workbench opens Homebrew directly from its sidebar. Opening it read the installed package list from the local catalog. The cleanup preview estimated 77.8 MB on the test Mac. Expanding the disclosure showed Homebrew’s proposed removals. Cancel dismissed the sheet. No live package upgrade or cache deletion was part of this check.

A native fixture using the same SwiftUI view showed the installer action when Homebrew was absent. The official download URL resolved to an HTTP 200 attachment named Homebrew.pkg. In dark appearance, a mixed list showed installed and available versions, including a pinned formula. Pressing Update All refreshed the list and showed completion. Confirming the fixture cleanup displayed the space reclaimed. Installation, privileged cask upgrades, spoken VoiceOver and custom-prefix runtime behavior remain unverified.

The native build, all 258 core tests and all 46 hosted tests passed. The Homebrew tests exercise executable discovery, JSON parsing, pinned packages, fixed command arguments, separate output and diagnostic pipes, failure after a partial upgrade, overlapping actions, installer return, cleanup review, cancellation and an empty preview.

[Privacy page verification](../air/homebrew-privacy-2026-12-04.md)

## Package management and native controls

On 4 December 2026 the development Workbench gained a Packages tab. Searching the live catalog for Firefox showed its installed cask, available release channels and a related formula. Homebrew accepted the install and uninstall command shapes in dry runs. An isolated native fixture exercised Install, cancellation with Escape, confirmed Uninstall and refreshed results. The installed catalog on the test Mac was used for read-only checks.

The core suite includes search ordering, package kinds, tap-qualified names, installed-only entries and invalid operands. A hosted test uses a temporary executable to install and uninstall a disposable cask, refuse removal of a required formula, and reconcile a concurrent external installation. The regular build passed 259 core tests and 47 hosted tests. A real administrator-authorized cask installation and removal were outside this run.

A source review found native TabView in Settings, NavigationSplitView in the Workbench, and shared glass/solid button styles in operation footers. Homebrew’s toolbar now uses the macOS 27 tab picker and a visible system glass background. The accessibility tree reported a tab group with two choices. Native window captures checked the default layouts of all six other updated content pickers, covering QR Code, Base64, File List, Markdown Digest, Example Copy and Text Cleanup. The review covered control choice and layout. Spoken VoiceOver and the complete accessibility settings matrix remain open.

## Packages layout

At 800 pt wide the Workbench showed both tabs and the refresh button. Its list scrolled through 97 installed packages, and searching for Firefox returned six matches. In the native fixture, light and dark window captures confirmed that package rows and headings have no horizontal rules. Switching to Maintenance and back preserved the query, Clear Search restored the installed list, and Escape dismissed the named uninstall confirmation. The native build, 259 core tests and 48 hosted tests passed, including a regression test that keeps the list visible during a catalog reload. [Installed groups in light appearance](images/homebrew-installed-packages.png) · [Search results in dark appearance](images/homebrew-package-search-dark.png)

The package type control was checked in the 800 pt Workbench against the live catalog and in light and dark native fixtures. A fixture search for `inkscape` returned one formula and two casks. Switching tabs preserved the cask selection and query. Show All Types recovered a match in the other type, and clearing the query restored installed casks. With 121 formula matches, Show More expanded the first 50 rows to 100. Switching types reset pagination. The build, all 260 core tests and 48 hosted tests passed.

The Liquid Glass pop-up button beside search fit the 800 pt Workbench and returned five casks for a live Firefox search. In the native fixture, clicking the edge of the glass control opened the menu. It showed all three options and a checkmark beside Casks. Up Arrow and Return selected Formulae and updated the results while retaining the query. The accessibility tree exposed a pop-up button named Package type with the current selection as its value.

## Package details, maintenance and setup transfer

The 800 pt development Workbench opened details for an installed formula and showed its description, versions, installation reason, homepage and ten installed dependents. A live export and import preview found all 28 exported entries already on the Mac. Service discovery returned two records and Homebrew reported no unused dependencies.

In a dark native fixture, the individual Update action refreshed the list, a pinned formula had no update button, and confirming the dependency sheet removed the two reviewed fixture entries. Starting a fixture service changed its status to Running and exposed Stop and Restart. The native open panel opened a Brewfile review showing one missing item and two installed items. Escape dismissed the review. These screenshots use sample package data. [Maintenance](images/homebrew-maintenance-tools.png) · [Package details](images/homebrew-package-details.png) · [Brewfile review](images/homebrew-brewfile-review.png)

The native build, 262 core tests and 52 hosted tests passed. Coverage includes formula and cask metadata, typed upgrades, changed cleanup candidates, pin handling, Brewfile parsing, partial restore and retry, and service ownership and status. Package changes and service mutations ran against fixtures. Privileged operations and spoken VoiceOver were outside this pass.

## Package details and filter alignment

In a 620 pt native fixture, switching among All Types, Formulae and Casks kept the search field at 460 pt and the glass pop-up at 112 pt, with both controls at the same positions for every choice. In the 800 pt Workbench the controls also stayed in place, at 415 pt and 112 pt respectively. The bordered fixture rendering held its position as well. Clicking near either end of the glass opened the menu. Arrow keys and Return selected Casks and retained the search query. A hosted regression test checks both control frames and all three selections.

An installed formula in light appearance showed ten dependents on expansion. The Done button stayed in place when the list scrolled, and Return closed the sheet. An available cask in dark appearance showed its tap and available version. Escape returned to the filtered results. The native build, 262 core tests and 53 hosted tests passed. [Installed formula](images/homebrew-package-details.png) · [Available cask](images/homebrew-cask-details.png)

## Storage breakdown and security advisories

On 4 December 2026, View storage breakdown in the 800 pt Workbench measured the live installation and displayed the same package totals as Homebrew’s size report, alongside its cleanup estimate. A light native fixture opened details for a ranked formula and expanded ten installed dependents. [Storage breakdown](images/homebrew-storage.png)

The dark fixture put the highest severity first, opened the advisory disclosure and exposed its OSV link. Expanding coverage named the skipped formula. The pinned formula showed its available version, while the eligible formula offered Update & Recheck. Running that action refreshed the scan and retained its incomplete coverage notice. Homebrew 7.0.19 also produced a complete OSV report for a disposable Brewfile containing one public, uninstalled formula. The app parser read that report. Updates and partial failures used fixtures. [Security advisories](images/homebrew-security.png)

The native build, 265 core tests and 55 hosted tests passed. Tests cover ranked storage, incomplete or malformed output, unavailable cleanup estimates, advisory exit codes and diagnostics, scan coverage, pinned formulae and rechecking after a partial upgrade.

## Command search, dependency retention and update receipts

On macOS 27.2.1, a native SwiftUI fixture exercised both light and dark appearances. Pasting `zsh: command not found: rg` showed the formula that provides the command. Installing it changed the row action to Uninstall. Searching for `rg` also preserved ordinary package-name matches. The accessibility tree exposed the provided command.

Keeping one formula removed it and its required dependency from the cleanup review and updated the removal count. After an interrupted Update All, the receipt showed one observed version change and one formula that still needed attention. Each accessible row included the package, kind, outcome and observed versions. Escape dismissed the sheet. Package mutations in this walkthrough used fixture data.

## Administrator approval

The installed Release build showed the approval notice beside the Install action for Temurin. The bundled macOS authorization script compiled, and the installed Homebrew 7.0.19 runtime validated the official Temurin cask’s direct installer metadata. A stale checksum and an unsigned flat installer were rejected in separate checks. The fixed installer command was exercised as an ordinary user with its final installation action replaced by a test sentinel. Only the macOS authorization transport handles credentials. Apple documents the mechanism in [Technical Note TN2065](https://developer.apple.com/library/archive/technotes/tn2065/_index.html).

The receipt fixture uses a temporary Caskroom and an in-memory authorization response. It exercises Homebrew’s package artifact, receipt writer and version cleanup. Cancellation preserved the old staged package and receipt. Approval finalized the new version. An upgrade requiring removal of the old payload stopped before requesting approval. Run it from the repository root with the tested Homebrew runtime.

```sh
HOMEBREW_NO_SUDO=1 HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_DEV_CMD_RUN=1 \
  brew ruby -- "$PWD/scripts/fixtures/brew-installer-receipt.rb"
```

The Debug and Release builds passed, along with 270 core tests and 67 hosted tests. The adapter uses the installed Homebrew Ruby cask API, whose behavior can change across releases. A live administrator-authorized installation and the authentication choices presented on managed Macs or Touch ID hardware remain manual acceptance checks.

## Guided installs, removals and remaining updates

The native package list, details sheet and batch review were exercised with fixture data at 535 and 880 pt window widths in light and dark appearances on macOS 27.2.1. Install for Me identified the personal Applications folder. Opening that decision from package details kept one sheet onscreen. Escape returned to the details, approving changed the package row to Uninstall, and skipping the last batch decision returned to Maintenance. The removal review displayed the installed and available versions side by side. The reduced-transparency and increased-contrast alternatives use the shared native footer style. [Personal install sheet](images/homebrew-personal-install.png) · [Update review sheet](images/homebrew-guided-update-dark.png) · [Apple’s sheet guidance](https://developer.apple.com/design/human-interface-guidelines/sheets) · [Apple’s button guidance](https://developer.apple.com/design/human-interface-guidelines/buttons)

Homebrew 7.0.19 extracted an unsigned no-payload test package from disposable ZIP and DMG fixtures. The extracted installer matched the original bytes and changed archive hashes were rejected. A read-only review of a locally installed JDK resolved its literal macOS receipt to its specific bundle. The isolated receipt worker rejected changed reviews, shared bundles, unreviewed files and an unsigned replacement. A simulated installer failure restored the original bundle. A successful simulated replacement preserved the replacement receipt, and removal forgot only the reviewed receipt. Run the receipt worker fixture as an ordinary user with `/usr/bin/ruby scripts/fixtures/brew-guided-receipts.rb`.

The Debug and Release builds passed, along with 271 core tests and 71 hosted tests. Hosted tests exercised personal installation, confirmation before replacing a package, continuing Update All past a blocked package, checking vendor evidence independently of Homebrew, and retrying Homebrew record cleanup after a verified removal. The system password or Touch ID interaction, live vendor GUI completion and privileged changes to a real package remain manual acceptance checks.

The package details sheet was checked in light and dark mode with a cask, a formula and a package without a homepage. The native Homepage link appeared between the description and version information, exposed a link role to accessibility, and delivered the selected package’s URL to the test URL handler. The package without a homepage omitted the link and kept its Install and Close actions.

## UI consistency audit, December 4, 2026

Reviewed the installed build at `1ae60d7` in a 1000 × 752 pt Workbench. Additional checks used the same SwiftUI views with fixture package data in 540 and 820 pt windows in light and dark appearances. Keyboard checks included Command-F, Return, Command-Return and Escape. Installer and package-change scenarios used simulated Homebrew commands. Spoken VoiceOver and system contrast preferences were outside this pass.

| Screen | Reproduced behavior | Suggested correction |
| --- | --- | --- |
| Update All → Review Remaining | For a cask with a developer installer, the sheet showed “Continue with the developer” and “Open Installer.” Only the accessibility labels named the package within the sheet. | Include the package name in the visible heading or subtitle, including on the developer website handoff. [Screenshot](images/homebrew-batch-installer-audit.png) |
| Packages → Continue Installation | When the staged version differed from the current recipe, the instruction to check for updates appeared in the dimmed Packages list. The open details sheet gave no feedback. | Put the instruction beside Continue Installation in the active sheet. |
| Packages → empty search | In the same Workbench window, the search field moved from y = 158.5 pt to y = 357 pt when the last match disappeared. The type filter moved with it. | Keep the heading, search field and filter anchored. Center the empty state in the space below them. |
| Packages → command search | After a command lookup failed, the screen offered Retry Lookup and also reported that Homebrew couldn’t find a formula. | Show one lookup error with Retry. Reserve the no-match message for a completed lookup. [Screenshot](images/homebrew-command-lookup-audit.png) |
| Maintenance → Package updates | With one outdated, pinned formula, “No available updates” appeared directly above “1 → 2” and “Pinned.” | Summarize pinned updates separately from packages eligible for Update All. |
| Maintenance → cleanup reviews | Cache cleanup used a small trash symbol and a prominent blue Clean Up action. The adjacent dependency review used the shared icon heading and a neutral Remove action. | Use the shared heading and consistent destructive-action styling across both reviews. [Apple’s button guidance](https://developer.apple.com/design/human-interface-guidelines/buttons) |
| Maintenance → Brewfile import | With one missing item, neither Return nor Command-Return activated Add 1 Missing Item. Escape dismissed the sheet. Other file reviews use the shared review button with both submission shortcuts. | Apply the existing review shortcut after the user has reviewed the proposed additions. |

### Corrections and verification

The package search field and type filter held their positions across the installed list, a failed lookup, an empty result after Retry, and Clear Search. Only a completed lookup with zero results showed the no-match message. A pinned-only update list identified its pinned update and offered Check for Updates. Cache and dependency cleanup used the same heading and destructive button styles. Return left the cache preview open. [Command lookup after the fix](images/homebrew-command-lookup-retry.png)

Both the installer and developer website handoffs named the package in the sheet. Continue Installation showed stale-version guidance above the footer, with the versions still visible. Opening a staged installer from Storage kept the decision in the same sheet, and Cancel returned to its package details. Return and Command-Return each submitted a reviewed Brewfile exactly once in separate runs. Escape dismissed the review. [Installer review after the fix](images/homebrew-batch-installer-reviewed.png)

The installed Release was checked again in the same 1000 × 752 pt Workbench. The search field stayed at y = 158.5 pt and the filter at y = 156.5 pt when the last result disappeared. Additional native UI checks used fixture data in light and dark appearances at 540 and 820 pt window widths. Package installations, removals and developer handoffs were simulated. Both Debug and Release builds passed, along with 271 core tests and 72 hosted tests.

## Adopt Apps · 8 December 2026

On macOS 27.2.1 with Homebrew 7.0.20, a read-only scan found 11 potential matches after excluding paths already managed under other cask names. A separate Homebrew process revalidated all 11 selections. A name match alone only qualifies an app for review.

Run `HOMEBREW_NO_SUDO=1 HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 brew ruby -- "$PWD/scripts/fixtures/brew-adoption.rb"` to exercise adoption in temporary Applications and Caskroom directories. The fixture supplies a local recipe and substitutes a prepared download for network access. Homebrew’s installer kept the original app and its contents, linked the staged path and wrote a requested-install receipt. A changed selection, existing staging directory, wrong bundle ID, different build and repeated adoption were rejected. The scan skipped a symbolic link and an App Store receipt. Separate codesign checks accepted matching and rejected mismatched identities.

The core suite passed 272 tests and the hosted suite passed 73. Tests cover argument validation, missing receipts, a refreshed package list, inclusion in update results and repeat protection. No personal app was adopted or upgraded during these checks.

Debug and Release builds passed. The installed Release showed Adopt Apps beside the package count. The sheet displayed local icons, paths and versions. Searching by cask name opened a review with the official cask link, app location and both versions. Escape returned to the filtered list, Scan Again preserved the search and Close returned to Packages. The live check stopped before confirmation. No multi-cask selection was available in the final scan.

## Package action icons · 8 December 2026

In the installed Release, a search with one installed cask and five available packages showed a trash icon and five aligned download icons. The accessibility tree named each action, package and type. Clearing search restored the installed list. The Adopt Apps icon beside Refresh opened the matching sheet and Close returned to Packages. No packages were changed. The live catalog had no outstanding updates, so the individual update icon was checked in the hosted test.

Debug and Release built successfully. All 272 core and 74 hosted tests passed. The new hosted check verifies that install, uninstall, review, update and keep use distinct available SF Symbols, name the package and have equal fitting sizes with at least a 28 pt target. Spoken VoiceOver was not tested.

## Installed apps and App Management · 8 December 2026

The Apps tab supersedes the earlier Adopt Apps sheet in Packages. Compared the local Updatest 3.1.2 source menu and row actions with Homebrew’s installed cask records. CloakTools labels managed copies by their exact target paths. Can Adopt is limited to candidates supported by the existing verification and installation checks.

In the installed Release on macOS 27, All Apps showed 110 local apps, Homebrew showed 13 and Can Adopt showed 11. Verified the toolbar, app icons, versions and trailing actions in dark appearance. Command-F found a candidate. The plus opened the correct path, cask link and versions. App Management opened the corresponding pane in System Settings. Escape returned to the filtered list. Clearing search preserved the source filter. A managed app’s info button opened package details with its homepage. Returning to All Apps restored the count.

Debug and Release builds passed. The core suite passed 274 tests and the hosted suite passed 76. Coverage includes nested applications, embedded helpers, symbolic links, duplicate names, source filtering, recognition of a denied app operation, version mismatch guidance, a missing receipt and a successful retry. The disposable Homebrew fixture injected an operation denial after linking the app, verified the original inode and contents and absence of an installed receipt, then retried successfully. No personal app was adopted or privacy setting changed. A live macOS authorization and spoken VoiceOver were not exercised.

### Adoption with existing permissions · 8 December 2026

After App Management was enabled, a live retry still failed during a recursive group change. All entries already had Homebrew’s expected group and modes. The corrected runner checks the entire tree without following links. When no changes are needed it uses Homebrew’s underlying adoption phase for the reviewed app. Otherwise it retains Homebrew’s standard app permission handling.

The disposable fixture verified a writable file, a group mismatch, an external symlink, denial and retry. The installed Release then successfully adopted the existing Updatest 3.1.2 bundle. The Apps row switched to Homebrew details. Homebrew listed the correct version, recorded installation on request and linked the original bundle. A before-and-after digest of paths, file identities, ownership, modes, symlink destinations and file contents matched. Deep signature verification passed. Debug and Release builds, all 274 core tests and 76 hosted tests passed.

### Mac App Store update checks · 8 December 2026

On macOS 27 the installed Release detected 11 apps with receipts. Two newer Mac versions matched both entries on the App Store’s Updates page. Three apps without matching Mac listings were marked unverified. Maintenance and the Apps source filter shared the check. Open Updates reached Apple’s Update All control. Selecting one app reached its product page with Update available. Refreshing the catalog repeated the same result. No update was started.

Core tests cover region conversion, deduplication, batching, version comparison, bundle and platform matching, minimum macOS requirements, missing IDs and malformed responses. Hosted tests cover manual lookup, retry after a connection failure and Workbench search. An actual installation, change of Apple account, spoken VoiceOver and a Mac without Homebrew were not exercised.

The initial status text could push the header above the toolbar. After adjusting wrapping, the sidebar, search control, source filter and status were visible before and after the check at 1000 × 752 pt. Debug and Release builds passed along with 278 core tests, 79 hosted tests and the Air design, portability and README checks.

### App and package list refinement · 8 December 2026

In the 1000 × 752 pt Workbench in light appearance, Maintenance showed three package updates and two App Store updates. The version changes and trailing actions aligned across the two sections. All Apps showed 110 apps, with the source under each name. The App Store filter showed two updates first, six current apps and three unverified apps. A Command-F search narrowed the list to two updates and one current app. Clearing the search restored all three groups and retained the source filter. No package or app update was started.

Core tests check that a different path or changed version cannot inherit an earlier update or current status. The current, available, incompatible and unverified cases use the same report as Maintenance. This pass did not exercise spoken VoiceOver or dark appearance.

### App Management navigation and refresh · 9 December 2026

The sidebar, navigation title and Workbench search now use App Management. Hosted tests cover searches for the new name, Homebrew, brew and App Store updates. They also verify the Apps toolbar rescans locally before an explicit check, repeats the lookup only in the App Store filter after the first request, and retries after a simulated connection failure. Search and filter frames matched across Apps and Packages at 520 pt, including the transition from Check App Store to Open App Store after a failed lookup.

At 1000 × 752 pt in light appearance, verified the separate Homebrew and App Store summaries with actions below each one. In Apps, the App Store filter showed a single toolbar refresh. The first explicit check put the app count, check time and Open App Store in the heading row. Refresh preserved the selected filter and update groups. No app or package update was started. Dark appearance and spoken VoiceOver were not exercised.
