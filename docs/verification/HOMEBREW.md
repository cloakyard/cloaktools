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
