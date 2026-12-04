import CloakToolsCore
import SwiftUI

struct SmartRenameView: View {
    @Bindable var review: SmartRenameReview
    let close: () -> Void

    private func folderPath(_ folder: URL) -> some View {
        Label((folder.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(folder.path)
    }

    var body: some View {
        let hasPending = review.rows.contains(where: \.pending)
        let unavailable = SmartRenameSuggestions.unavailableReason
        let folders = Set(review.rows.map { $0.file.source.deletingLastPathComponent() })
        VStack(alignment: .leading, spacing: 12) {
            DialogHeading(title: "Smart Rename", subtitle: "Apple Intelligence suggests names on this Mac using filenames, image previews and text excerpts.",
                          symbol: WorkbenchTool.smartRename.symbol)
            if hasPending {
                LabeledContent("Naming style") {
                    TextField("Optional, e.g. short names with hyphens", text: $review.style)
                        .textFieldStyle(.bordered).textInputBorderShape(.roundedRectangle).accessibilityLabel("Naming style")
                }
                .disabled(review.task.busy)
                if let unavailable {
                    Text(unavailable + " You can also edit names below.").font(.callout).foregroundStyle(.secondary)
                }
            }
            List($review.rows) { $row in
                HStack(alignment: .center, spacing: 10) {
                    if row.renamed != nil {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Renamed")
                    } else {
                        Toggle("Include \(row.file.source.lastPathComponent)", isOn: $row.included)
                            .toggleStyle(.checkbox).labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(row.file.source.lastPathComponent).font(.subheadline.weight(.medium))
                            .lineLimit(1).truncationMode(.middle).help(row.file.source.path)
                        if folders.count > 1 {
                            folderPath(row.file.source.deletingLastPathComponent())
                        }
                        if let renamed = row.renamed {
                            Text(renamed.lastPathComponent).textSelection(.enabled)
                        } else {
                            HStack(spacing: 3) {
                                TextField("New name", text: $row.stem)
                                    .textFieldStyle(.bordered).textInputBorderShape(.roundedRectangle)
                                    .accessibilityLabel("New name for \(row.file.source.lastPathComponent)")
                                    .onChange(of: row.stem) { row.error = nil }
                                if !row.file.suffix.isEmpty { Text(row.file.suffix).foregroundStyle(.secondary) }
                            }.disabled(!row.included)
                            if let error = row.error {
                                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }.padding(.vertical, 4)
            }.disabled(review.task.busy)
            if folders.count == 1, let folder = folders.first {
                folderPath(folder)
            }
            if review.renamedCount > 0 {
                Text("Renamed \(review.renamedCount) of \(review.rows.count) files.").font(.callout)
            } else {
                Text("Rename applies the checked changes in each file’s current folder.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            OperationFeedback(activity: review.currentFile ?? review.task.activity,
                              cancellation: review.task.notice, error: review.task.error ?? review.validationError)
            DialogFooter {
                if hasPending || review.renamedCount == 0 || review.task.busy {
                    ReviewDismissButton(busy: review.task.busy, cancel: review.task.cancel, close: close)
                }
            } actions: {
                if !review.task.busy {
                    if hasPending, unavailable == nil {
                        let title = review.attemptedSuggestions ? "Suggest Again" : "Suggest Names"
                        if review.changes.isEmpty {
                            ReviewDefaultButton(title: title, action: review.generate)
                        } else {
                            Button(title, action: review.generate).modifier(DialogActionStyle())
                        }
                    }
                    if !review.changes.isEmpty {
                        let count = review.changes.count
                        ReviewDefaultButton(title: "Rename \(count) \(count == 1 ? "File" : "Files")", action: review.apply)
                            .disabled(review.validationError != nil)
                    } else if review.renamedCount > 0 {
                        DialogDoneButton(action: close)
                    }
                }
            }
        }.padding(20).frame(minWidth: 440, minHeight: 420)
    }
}
