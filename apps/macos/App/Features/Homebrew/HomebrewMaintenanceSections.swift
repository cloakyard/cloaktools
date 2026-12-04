import AppKit
import CloakToolsCore
import SwiftUI

struct HomebrewMaintenanceSections: View {
    let model: HomebrewModel
    @State private var expanded = false

    var body: some View {
        Section("Brewfile") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Save your tools and apps for another Mac, or review a Brewfile to install missing items.")
                HStack {
                    Button("Export…", systemImage: "square.and.arrow.up") { exportFile() }
                    Button("Import…", systemImage: "square.and.arrow.down") { importFile() }
                }
                .modifier(DialogActionStyle()).disabled(model.activity != nil)
                if let activity = model.activity, activity.area == .brewfile {
                    OperationFeedback(activity: model.restoreProgress.map { "Restoring " + $0 + "…" } ?? activity.label)
                } else if model.noticeArea == .brewfile, let message = model.maintenanceNotice {
                    Label(message, systemImage: "checkmark.circle").font(.callout)
                }
            }
            .padding(.vertical, 4)
        }
        if !model.services.isEmpty || model.serviceError != nil {
            Section {
                DisclosureGroup(isExpanded: $expanded) {
                    if let problem = model.serviceError {
                        Text(problem).font(.callout).textSelection(.enabled)
                        Button("Retry") { Task { await model.refreshServices() } }
                    } else {
                        if let activity = model.activity, activity.area == .services {
                            OperationFeedback(activity: model.activityLabel ?? activity.label)
                        }
                        ForEach(model.services) { service in
                            LabeledContent {
                                if let p = service.package, service.user == nil || service.user == NSUserName() {
                                    Menu("Manage") {
                                        if service.status != "started" {
                                            Button("Start") { change(.start, p) }
                                        }
                                        if service.status != "none" && service.status != "stopped" {
                                            Button("Stop") { change(.stop, p) }
                                            Button("Restart") { change(.restart, p) }
                                        }
                                    }
                                    .fixedSize().disabled(model.activity != nil)
                                    .accessibilityLabel("Manage \(service.name)")
                                }
                            } label: {
                                Text(service.name)
                                Text(status(of: service))
                            }
                        }
                        Text("Starting or restarting a service also starts it at login.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Background services", systemImage: "gearshape.2")
                }
                .accessibilityLabel("Background services")
                .onChange(of: expanded) { if expanded { Task { await model.refreshServices() } } }
            }
        }
    }

    private func status(of service: BrewService) -> String {
        let state = switch service.status {
        case "started": "Running"
        case "none", "stopped": "Stopped"
        default: service.status.capitalized
        }
        if let user = service.user, user != NSUserName() { return "\(state) · Managed by \(user)" }
        return state
    }

    private func change(_ action: BrewServiceAction, _ package: BrewPackageID) {
        Task { await model.perform(.service(action, package)) }
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.title = "Export Brewfile"
        panel.nameFieldStringValue = "Brewfile"
        panel.canCreateDirectories = true
        panel.chooseURL { url in
            Task { await model.perform(.exportBrewfile(url)) }
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.title = "Import Brewfile"
        panel.prompt = "Review"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.chooseURL { url in
            Task { await model.perform(.importBrewfile(url)) }
        }
    }
}

struct BrewDependencyReviewView: View {
    let model: HomebrewModel

    var body: some View {
        if let review = model.dependencyReview {
            VStack(alignment: .leading, spacing: 12) {
                DialogHeading(title: "Review unused dependencies", subtitle: review.changed
                              ? "Your installation changed. Review the remaining formulae."
                              : "Keep any tools you use directly. Homebrew can remove the rest.",
                              symbol: "shippingbox")
                List(review.packages) { package in
                    HStack {
                        Text(package.name).textSelection(.enabled)
                        Spacer()
                        Button("Keep Installed") { Task { await model.perform(.keepDependency(package)) } }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
                            .disabled(model.activity != nil)
                            .accessibilityLabel("Keep \(package.name) installed")
                            .help("Keep this formula during future dependency cleanups")
                    }
                    .listRowSeparator(.hidden)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                if let activity = model.activity, case .keepDependency = activity {
                    OperationFeedback(activity: model.activityLabel ?? activity.label)
                } else if let failure = model.maintenanceFailure, case .keepDependency = failure.action {
                    HomebrewFailureView(failure: failure)
                } else if model.noticeArea == .cleanup, let notice = model.maintenanceNotice {
                    Text(notice).font(.callout).foregroundStyle(.secondary)
                }
                DialogFooter {
                    Button("Close") { model.dependencyReview = nil }
                        .keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
                        .disabled(model.activity != nil)
                } actions: {
                    Button("Remove \(review.packages.count) \(review.packages.count == 1 ? "Formula" : "Formulae")", role: .destructive) {
                        Task { await model.perform(.removeDependencies) }
                    }
                    .modifier(DialogActionStyle()).disabled(model.activity != nil)
                }
            }
            .padding(20).frame(width: 460, height: 360)
            .interactiveDismissDisabled(model.activity != nil)
        }
    }
}

struct BrewRestoreReviewView: View {
    let model: HomebrewModel
    let review: BrewRestoreReview

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review Brewfile").font(.title2.weight(.semibold))
            Text(review.filename).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            if review.missing.isEmpty && review.present.isEmpty {
                ContentUnavailableView("Empty Brewfile", systemImage: "doc")
            } else {
                List {
                    entries(review.missing, title: "To add")
                    entries(review.present, title: "Already on this Mac")
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                if !review.missing.isEmpty {
                    Text("Homebrew also installs any required dependencies.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            DialogFooter {
                if !review.missing.isEmpty {
                    Button("Cancel") { model.restoreReview = nil }
                        .keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
                }
            } actions: {
                if review.missing.isEmpty {
                    DialogDoneButton { model.restoreReview = nil }
                } else {
                    Button("Add \(review.missing.count) Missing \(review.missing.count == 1 ? "Item" : "Items")") {
                        Task { await model.perform(.restore) }
                    }
                    .modifier(DialogActionStyle(prominent: true)).disabled(model.activity != nil)
                }
            }
        }
        .padding(20).frame(width: 460, height: 370)
        .onExitCommand { model.restoreReview = nil }
    }

    @ViewBuilder private func entries(_ items: [BrewfileEntry], title: String) -> some View {
        if !items.isEmpty {
            Text("\(title) (\(items.count))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.top, 6).accessibilityAddTraits(.isHeader).listRowSeparator(.hidden)
            ForEach(items) { entry in
                LabeledContent {
                    Text(entry.type).font(.caption).foregroundStyle(.secondary)
                } label: {
                    Text(entry.name)
                    if case .tap(let tap) = entry, let remote = tap.remote {
                        Text(remote).font(.caption).textSelection(.enabled)
                    }
                }
                .listRowSeparator(.hidden)
            }
        }
    }
}
