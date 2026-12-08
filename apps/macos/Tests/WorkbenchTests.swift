import SwiftUI
import Testing
import CloakToolsCore
@testable import CloakTools

@Test func workbenchCatalogFindsOutcomesAndHonorsToolSelection() {
    for query in ["App Management", "Homebrew", "brew", "app store updates", "manage homebrew"] {
        #expect(WorkbenchTool.matching(query, developerEnabled: false) == [.homebrew])
    }
    #expect(WorkbenchCategory.homebrew.rawValue == "App Management")
    #expect(WorkbenchTool.matching("shrink photo", developerEnabled: false) == [.fit])
    #expect(WorkbenchTool.matching("MERGE pdf", developerEnabled: false) == [.pdf])
    #expect(!WorkbenchTool.matching("json", developerEnabled: false).contains(.json))
    #expect(WorkbenchTool.matching("shell arguments", developerEnabled: false).isEmpty)
    #expect(WorkbenchTool.matching("shell arguments", developerEnabled: true) == [.copy])
    #expect(WorkbenchTool.matching("pretty print", developerEnabled: true) == [.json])
    #expect(Set(WorkbenchCategory.allCases.flatMap(\.tools)) == Set(WorkbenchTool.allCases))
}

@Test func workbenchSearchPrioritizesDirectMatchesAndFallsBackToCategories() {
    #expect(WorkbenchTool.matching("PDF", developerEnabled: false) == [.pdf, .pages, .newFile, .optimize])
    #expect(WorkbenchTool.matching("Swift", developerEnabled: true) == [.newFile])
    #expect(WorkbenchTool.matching("Swift", developerEnabled: false).isEmpty)
    #expect(WorkbenchTool.matching("JSON", developerEnabled: true).first == .json)
    #expect(WorkbenchTool.matching("finder paths", developerEnabled: false) == [.copy])
    #expect(Set(WorkbenchTool.matching("Finder Tools", developerEnabled: false)) == Set(WorkbenchCategory.finder.tools))
    #expect(WorkbenchTool.matching("   ", developerEnabled: true).isEmpty)
    for category in WorkbenchCategory.allCases {
        #expect(Set(category.tools).count == category.tools.count)
    }
}

@MainActor @Test func workbenchRestoresSearchAfterReviewAndSheetDismissal() {
    let navigation = WorkbenchNavigation()
    navigation.showWindow = {}
    navigation.browse(.text)
    navigation.query = "merge pdf"
    #expect(navigation.present(.pdf) { _ in Text("Review") })
    #expect(!navigation.isSearching)
    navigation.back()
    #expect(navigation.query == "merge pdf" && navigation.category == .text)
    #expect(navigation.drafts[.pdf] != nil)
    navigation.show(.pdf)
    navigation.close(.pdf)
    #expect(navigation.query == "merge pdf" && navigation.drafts.isEmpty)
    navigation.query = "test link"
    navigation.show(.testLink)
    navigation.back()
    #expect(navigation.query == "test link" && navigation.category == .text)
    navigation.show(.testLink)
    navigation.browse(.files)
    #expect(navigation.query.isEmpty && navigation.category == .files)
}

@MainActor @Test func returningToSearchHonorsDeveloperVisibilityChanges() {
    let navigation = WorkbenchNavigation()
    navigation.browse(.developer)
    navigation.query = "template"
    navigation.show(.templates)
    navigation.hideDeveloperCategory()
    navigation.back()
    #expect(navigation.category == .finder && navigation.query == "template")
}

@MainActor @Test func independentFinderRequestsPreserveAnOpenDraft() {
    let navigation = WorkbenchNavigation()
    var busy = true
    var finishes = 0
    navigation.showWindow = {}
    navigation.browse(.media)
    #expect(navigation.present(.pdf, busy: { busy }, finish: { finishes += 1 }) { _ in Text("First selection") })
    #expect(navigation.category == .media)
    #expect(navigation.page == .pdf)
    navigation.browse(.files)
    #expect(navigation.drafts[.pdf] != nil)
    #expect(!navigation.present(.pdf) { _ in Text("Second selection") })
    #expect(navigation.page == nil)
    #expect(navigation.hasBusyDraft)
    navigation.close(.pdf)
    #expect(finishes == 0)
    busy = false
    navigation.show(.pdf)
    navigation.close(.pdf)
    #expect(navigation.drafts.isEmpty)
    #expect(navigation.page == nil)
    #expect(finishes == 1)
}

@Test func folderReviewIncludesImplicitParentsAndExactSizes() throws {
    let prepared = try PreparedFileSet(definition: .notes, sources: [.builtIn(.markdown)], preferences: Preferences())
    let rows = FileSetReviewItem.outline(prepared)
    #expect(rows.map(\.path) == ["README.md", "assets", "notes", "notes/Notes.md"])
    #expect(rows.map(\.depth) == [0, 0, 0, 1])
    #expect(rows.map(\.bytes) == [0, nil, nil, 0])
}

@Test func workbenchFindsOptimizationFeaturesByTheirUserFacingNames() {
    #expect(WorkbenchTool.matching("watch folder", developerEnabled: false).first == .folderRules)
    for query in ["pipeline", "export pipeline"] {
        #expect(WorkbenchTool.matching(query, developerEnabled: false).first == .recipes)
    }
    for query in ["compress scan", "WebP", "JPEG XL"] {
        #expect(WorkbenchTool.matching(query, developerEnabled: false).contains(.optimize))
    }
}

@MainActor @Test func windowCloseKeepsEditedDraftsAndExplicitDiscardRequiresConfirmation() {
    let navigation = WorkbenchNavigation()
    navigation.showWindow = {}
    var finishes = 0
    var edited = true
    #expect(navigation.present(.cleanup, hasEdits: { edited }, finish: { finishes += 1 }) { _ in Text("Cleanup") })
    #expect(navigation.present(.createQR, hasEdits: { true }, finish: { finishes += 1 }) { _ in Text("QR") })
    #expect(!navigation.present(.readQR) { _ in Text("Second QR") })
    #expect(navigation.present(.json, hasEdits: { false }, finish: { finishes += 1 }) { _ in Text("Empty") })
    navigation.windowClosed()
    #expect(Set(navigation.editedDrafts) == [.cleanup, .createQR] && finishes == 1)
    navigation.show(.readQR)
    navigation.requestClose(.readQR)
    #expect(navigation.discarding == .readQR && navigation.draft(for: .readQR) != nil)
    navigation.discarding = nil
    #expect(navigation.drafts.count == 2)
    navigation.requestClose(.readQR)
    navigation.close(.readQR)
    #expect(navigation.draft(for: .createQR) == nil && finishes == 2)
    edited = false
    navigation.windowClosed()
    #expect(navigation.drafts.isEmpty && finishes == 3)
}

@MainActor @Test func finderImageGetsAnIndependentReviewWhenTheWorkbenchHasAQRDraft() throws {
    let model = AppModel()
    model.workbench.showWindow = {}
    model.presentQRCode()
    model.presentQRReader()
    #expect(model.workbench.page == .readQR && model.workbench.drafts.count == 1)
    let existingWindows = Set(NSApp.windows)
    let image = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    try QRCodeCreation.prepare("Independent review").png.write(to: image)
    defer { try? FileManager.default.removeItem(at: image) }
    model.presentQRReader(image: image)
    let window = try #require(NSApp.windows.first { !existingWindows.contains($0) && $0.windowController is QRCodeWindow })
    defer { window.close() }
    #expect(model.workbench.page == .readQR && model.workbench.drafts.count == 1)
    model.presentQRCode()
    #expect(model.workbench.page == .createQR && model.workbench.drafts.count == 1)
    model.workbench.windowClosed()
    #expect(model.workbench.drafts.isEmpty)
}

@MainActor @Test func blankQRModesAndUnfinishedFieldsHaveDistinctDraftStates() {
    let qr = QRCodeOperation()
    qr.draft.kind = .contact
    #expect(!qr.hasUnsavedChanges)
    qr.draft.organization = "Unfinished contact"
    qr.draft.kind = .text
    #expect(qr.hasUnsavedChanges)
    qr.draft.organization = ""
    #expect(!qr.hasUnsavedChanges)
}
