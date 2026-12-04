# Homebrew maintenance

Verified the development build on Apple silicon with macOS 27.2.1, Xcode 27.2 and Homebrew 7.0.19 on 4 December 2026.

The Workbench opens Homebrew directly from its sidebar. Opening it read the installed package list from the local catalog. The cleanup preview estimated 77.8 MB on the test Mac. Expanding the disclosure showed Homebrew’s proposed removals. Cancel dismissed the sheet. No live package upgrade or cache deletion was part of this check.

A native fixture using the same SwiftUI view showed the installer action when Homebrew was absent. The official download URL resolved to an HTTP 200 attachment named Homebrew.pkg. In dark appearance, a mixed list showed installed and available versions, including a pinned formula. Pressing Update All refreshed the list and showed completion. Confirming the fixture cleanup displayed the space reclaimed. Installation, privileged cask upgrades, spoken VoiceOver and custom-prefix runtime behavior remain unverified.

The native build, all 258 core tests and all 46 hosted tests passed. The Homebrew tests exercise executable discovery, JSON parsing, pinned packages, fixed command arguments, separate output and diagnostic pipes, failure after a partial upgrade, overlapping actions, installer return, cleanup review, cancellation and an empty preview.

[Privacy page verification](../air/homebrew-privacy-2026-12-04.md)
