# Finder Smart Rename

Verified on Apple silicon running macOS 27.2.1 with the on-device Apple Intelligence model available.

## Installed application, 3 December 2026

The local Release build from `5429b4f` reported version 0.7.0, build 20261203.1. Its ad-hoc signature passed deep, strict verification. Launch Services listed only `/Applications/CloakTools.app` and resolved the Finder action URL to that path. PlugInKit listed one enabled Finder extension inside the installed app.

| Check | Observed result |
| --- | --- |
| Workspace context menu | Right-clicking a selected PNG, PDF and text file showed **Smart Rename…**. The installed app received all three. The on-device model suggested names for the bicycle repair workshop, library roof estimate and apple-picking schedule. The preview preserved all three originals. |
| Collision, skip and retry | After preview, a fixture occupied the proposed PDF name and the text file was unchecked. Rename moved the PNG and reported the PDF conflict. The occupied file and the unchecked text file retained their contents. After clearing the fixture conflict, retry moved the PDF. Both renamed files preserved their extensions and original SHA-256 hashes. |
| Outside the workspace | **Services → Smart Rename with CloakTools** received both selected files. Closing after suggestions preserved both original names and hashes. |
| Automated checks | Debug and Release builds succeeded. All 256 core tests and 43 hosted tests passed, along with the Air design, portability and README checks. |

## Earlier development-build checks

- In the CloakTools Files workspace, right-clicking three selected files offered **Smart Rename…**. Choosing it opened one review with all three files. Outside the workspace, **Services → Smart Rename with CloakTools** opened a review with both selected text files. Finder had elected the older installed CloakTools extension, so these two menu checks used a temporary copy of the built host and extension with distinct registration identities. The temporary registrations were removed after the checks.
- The ordinary debug host received the multi-file Finder URL. **Suggest Names** recognized a bicycle repair workshop in a PNG, a reading room roof repair in first-page PDF text, and an orchard volunteer schedule in a text file. The native review displayed editable names and the original extensions. **Rename 3 Files** moved all three files in the fixture folder. Their SHA-256 hashes matched the originals, and the review marked each success.
- The native build and the full core and hosted test suites passed. Feature tests cover the menu and URL selection limits, mixed selections, file identity and extension preservation, case-only renames, duplicate suggestions, occupied names and dangling links, invalid model output, cancellation, skipped files, and retrying after a partial batch.
- Live checks used a local APFS volume. Offline File Provider items, network volumes, a device without an available Apple Intelligence model, and spoken VoiceOver were outside this run.
