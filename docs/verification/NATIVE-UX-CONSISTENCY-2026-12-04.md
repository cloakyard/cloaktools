# Native UX and consistency audit

Reviewed revision `9df50e3` on macOS 27.2.1 on 4 December 2026. The highest priority is retaining edited Workbench drafts when someone closes the window. The next priorities are preserving Homebrew reviews across navigation and making removal of a saved folder rule explicit.

## High priority

### 1. Closing the Workbench discards every idle draft

I typed different text into QR Create and Text Cleanup. Back and Resume preserved the text, and both tasks appeared under In Progress. I closed the Workbench with Settings still open. When I reopened the window, neither task appeared under In Progress and both editors opened blank. No confirmation appeared. Window dismissal checks for busy work, then the close handler finishes and removes every idle draft. [Window dismissal](../../apps/macos/App/Features/Workbench/WorkbenchView.swift#L125) · [Draft disposal](../../apps/macos/App/Features/Workbench/WorkbenchNavigation.swift#L84)

**Suggested fix and check.** Keep edited drafts in memory when the window closes while the app is running. If an action will discard unrecoverable edits, give the user a chance to keep them. Repeat the two-draft walkthrough and verify that empty or completed tasks still close without a prompt. [Apple’s alert guidance](https://developer.apple.com/design/human-interface-guidelines/alerts)

## Medium priority

### 2. Opening Packages can consume a pending cleanup review

In a delayed Homebrew fixture, I chose Review Unused Dependencies, then opened Packages for the first time before the preview finished. Packages loaded normally. Returning to Maintenance produced no review. Repeating the preview and staying on Maintenance showed the two formulae awaiting approval. When the pending action finishes, Packages starts a catalog read, and that read clears the model’s outstanding reviews. [Catalog loading](../../apps/macos/App/Features/Homebrew/HomebrewPackagesView.swift#L194) · [Review reset](../../apps/macos/App/Features/Homebrew/HomebrewModel.swift#L168)

**Suggested fix and check.** Let the review survive unrelated reads until the user confirms or dismisses it. Return to Maintenance after a delayed preview and verify that the same items can still be reviewed, with no removal before confirmation. Exercise the same sequence with a Brewfile import, which shares the reset logic.

### 3. Stop Watching deletes a saved folder rule

In General settings, Stop Watching immediately removes the rule from saved preferences, including its folder, file type and recipe choice. Pause Automation elsewhere in the same section is reversible. Links settings calls its equivalent removal action Delete Rule and asks for confirmation. This finding comes from source inspection. [Folder rule menu](../../apps/macos/App/Features/Settings/FolderRuleSettings.swift#L17) · [Preference save](../../apps/macos/App/App/AppModel.swift#L232) · [Routing rule deletion](../../apps/macos/App/Features/Settings/RoutingSettings.swift#L121)

**Suggested fix and check.** Label the existing action Remove Folder Rule and offer Undo or a named confirmation. Verify that cancelling retains the configured folder, file type and recipe, and that global Pause and Resume preserve all rules.

### 4. A local catalog failure sends the user to the wrong recovery action

I injected a transient catalog-read failure after Packages had displayed a successful list. The rows disappeared. The error directed me to Refresh Catalog and followed me to Maintenance, where that control was absent. Simply reopening Packages retried the local read successfully. The toolbar refresh also runs `brew update`, which is unnecessary for retrying that read. [Failure handling](../../apps/macos/App/Features/Homebrew/HomebrewModel.swift#L277) · [Refresh behavior](../../apps/macos/App/Features/Homebrew/HomebrewModel.swift#L178) · [Maintenance error presentation](../../apps/macos/App/Features/Homebrew/HomebrewView.swift#L56)

**Suggested fix and check.** Show an inline Retry in Packages that repeats the failed read. Retain the last successful list with a stale-data message and disable package changes until the installed inventory is verified. Confirm that Retry succeeds without a catalog update and that Maintenance shows its own status.

### 5. Command-F searches tools while the user is searching packages

With a filtered package list visible, Command-F focused Find a tool in the sidebar. Typing `git` replaced Packages with the global “No matching tools” screen. Both search fields have descriptive labels. The conflict is the shortcut’s scope. [Find command](../../apps/macos/App/App/CloakToolsApp.swift#L121) · [Workbench focus](../../apps/macos/App/Features/Workbench/WorkbenchView.swift#L131) · [Apple’s search-field guidance](https://developer.apple.com/design/human-interface-guidelines/search-fields)

**Suggested fix and check.** Route Command-F to the package field while Packages is active and keep Find a Tool available as a distinct command. Verify that entering `git` produces package results and that global tool search remains accessible from the keyboard.

### 6. A sidebar detour resets the Homebrew browser

I searched for `firefox` with Casks selected. Switching to Maintenance and back preserved both values. Visiting Text & Sharing via the sidebar and returning to Homebrew opened Maintenance. Packages then showed an empty search and All Types. [Homebrew navigation state](../../apps/macos/App/Features/Homebrew/HomebrewView.swift#L7) · [Workbench presentation](../../apps/macos/App/Features/Workbench/WorkbenchView.swift#L165)

**Suggested fix and check.** Keep the active Homebrew section, query and type filter for the lifetime of that Workbench window. Verify the same return behavior whether the detour uses the toolbar or the sidebar.

### 7. The two QR launchers disagree about what Resume opens

I typed into Create, switched the editor to Read, then went Back. The catalog offered Resume on Create. Opening the Read launcher started a second workspace with an empty Create tab. Going Back again showed two QR entries in In Progress, each with its own pair of tabs. [QR draft identity](../../apps/macos/App/App/AppModel.swift#L467) · [Resume lookup](../../apps/macos/App/Features/Workbench/WorkbenchView.swift#L232) · [Workbench capture](images/2026-12-04-qr-resume-entries.png)

**Suggested fix and check.** Give both Workbench launchers one QR draft. Each launcher should select its requested mode, and In Progress should resume the last active mode. Check that the typed content survives and that opening a separate image from Finder still supports an independent review.

## Lower priority

### 8. Package details leave the install decision one screen away

For an uninstalled cask in the fixture, the search row offered Install. Opening its details showed the description and version, but the only actions were Homepage and Done. To install after reading, the user must dismiss the sheet and find the row action again. [Details footer](../../apps/macos/App/Features/Homebrew/BrewPackageDetailsView.swift#L39) · [Row install action](../../apps/macos/App/Features/Homebrew/HomebrewPackagesView.swift#L184)

**Suggested fix and check.** Offer Install in the details of an available, uninstalled package. Use the existing install eligibility, progress and error handling. Verify that success updates the details and the originating row, and that an active install cannot be submitted twice.

## Coverage

Live walkthroughs covered Homebrew Maintenance and Packages, scoped search and filtering, package inspection, Workbench navigation, QR Create and Read, Text Cleanup, and Settings. The Links tester cleared its previous result when its input changed. Privacy and About were opened to check Settings navigation. The Workbench was inspected at 800 and 1,000 pt widths.

The delayed preview, catalog failure and uninstalled-package detail used the production Homebrew views and model with a controlled command runner. The walkthrough used temporary draft text and read-only package browsing. The saved folder-rule deletion finding was traced in source. Spoken VoiceOver, macOS 27.0, first-run onboarding and a live package installation were outside this pass. The [component audit](MACOS-27-COMPONENT-AUDIT.md) records the separate SDK and layout checks.
