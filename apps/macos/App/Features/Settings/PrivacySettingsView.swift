import SwiftUI

/// Native summary of the repository's PRIVACY.md; processing details remain app-specific.
struct PrivacySettingsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 14) {
                    Image(systemName: "lock.shield.fill").font(.system(size: 38))
                        .symbolRenderingMode(.hierarchical).foregroundStyle(.tint).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Privacy Policy").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text("Updated 9 December 2026").font(.callout).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("At a glance").font(.subheadline.weight(.semibold))
                    Label("Files and text are processed on this Mac", systemImage: "internaldrive")
                    Label("CloakTools has no accounts, advertising or analytics", systemImage: "lock.shield")
                    Label("Save Copies preserves originals", systemImage: "doc.on.doc")
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                Divider()
                policy
                Divider()
                SettingsExternalLink("Read the Full Privacy Policy", symbol: "doc.text", destination: AppLinks.privacy)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var policy: some View {
        VStack(alignment: .leading, spacing: 22) {
            policySection("On This Mac") {
                Text("""
                Preferences, saved templates, folder presets, file sets, export recipes and routing rules stay in your \
                user Library. Saved paths, template contents and rule patterns can contain personal information.
                """)
                Text("""
                Media export uses private temporary source copies and staging files. Normal completion removes them; \
                an abrupt exit can leave temporary files. Only recognized abandoned captures are cleaned up later.
                """)
            }
            policySection("Subtitles") {
                Text("Speech recognition and translation run on this Mac. macOS may download language models. Apple may collect translation usage and performance metrics, including the language pair. Audio and caption text stay on your device.")
            }
            policySection("Files and Clipboard") {
                Text("""
                Clipboard optimization is off by default. Enabling it lets CloakTools check new clipboard images and \
                replace one when a smaller version is ready. Other apps may read copied data under macOS controls. \
                Folder rules save matching files in Optimized Copies. Remove rules or disable clipboard optimization \
                in General. Replace Original keeps a backup beside the source. Recent Results stores local output and backup paths for up to 20 batches. Use Clear Recent Results to forget these paths.
                """)
                Text("""
                Metadata behavior depends on the tool. Image conversion excludes camera and location metadata; \
                Base64 image copies and reversible JPEG XL conversions preserve original bytes and metadata. PDFs and file lists can contain personal information. \
                Review output before sharing. A cloud-managed destination may synchronize through its own service.
                """)
            }
            policySection("Finder Tools") {
                Text("Smart Rename uses the on-device Apple Intelligence model. Filenames, naming instructions, image previews and text excerpts stay in the current review. Confirming Rename changes the selected names in their folders.")
                Text("Folder comparison reads both selected trees, including hidden files. Sharing collections keep paths in memory while open. Saved copies can retain personal metadata. Saving a folder structure as a file set stores the selected relative folder names in your Library.")
            }
            policySection("Links and Permissions") {
                Text("""
                Links are not prefetched and no browsing history is saved. Routing hands the original link to the chosen \
                app; its privacy policy then applies. Email links prepare a draft and never send mail.
                """)
                Text("""
                The main app runs outside App Sandbox; the Finder extension is sandboxed. macOS privacy permissions \
                still apply. User-selected Finder folder access is retained only in appropriately provisioned builds.
                """)
            }
            policySection("Updates") {
                Text(UpdatePrivacyCopy.details)
                Text("When you choose Check App Store, CloakTools sends numeric app IDs and the storefront region to Apple to compare public versions. Refreshing the App Store filter after that check repeats the lookup. Receipts and installed versions stay on this Mac. The App Store handles downloads and approval.")
                Text("Homebrew can contact configured sources for metadata and downloads. Brewfile export writes package names and tap sources to the file you choose. Import compares that file locally before you approve changes. Starting or restarting a service also configures it to launch at login. An advisory check sends formula sources and versions or revisions to OSV.dev through Homebrew, which may also contact GitHub. Update & Recheck repeats the lookup. Reports stay in memory.")
            }
            policySection("Diagnostics and Removal") {
                Text("""
                CloakTools does not upload crash reports or diagnostics. macOS diagnostics follow your system settings. \
                Restore your preferred link handlers before uninstalling. Removing the app leaves created files and \
                saved settings in place; the full policy explains how to remove local settings.
                """)
            }
        }
    }

    private func policySection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Group { content() }
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}
