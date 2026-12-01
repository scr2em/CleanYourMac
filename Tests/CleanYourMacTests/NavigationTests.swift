import CleanYourMacCore
import CleanYourMacUI
import CleanYourMacDesignSystem
import Foundation
import Testing

@MainActor private func waitForScan(_ store: AppStore) async throws {
    for _ in 0..<500 where store.isScanning { try await Task.sleep(for: .milliseconds(10)) }
}

@MainActor private func queryDemo(_ store: AppStore) async throws {
    await store.requery()
    // Demo startup can supersede this query; wait for its rows to be published.
    for _ in 0..<200 where store.queryID == 0 { try await Task.sleep(for: .milliseconds(10)) }
    try #require(store.queryID != 0)
}

@MainActor @Test func unscannedToolNeverInheritsAnotherToolsCompletion() async throws {
    let fixture = try Fixture(); defer { fixture.clean() }
    try fixture.write("app/package.json", "{}")
    try fixture.write("app/node_modules/fixture/index.js")
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(defaults: defaults, core: CoreEngine(journalPath: fixture.path + "/history.json"))
    store.roots = [fixture.path]
    store.scanPlace = .folders
    store.selectedModuleID = "node"
    store.scan()
    try await waitForScan(store)
    #expect(!store.isScanning)
    #expect(store.progress == "Scan complete")
    await store.requery()
    #expect(store.resultTotal == 1)
    let row = try #require(await store.rows(0..<1).first)
    #expect(row.moduleID == "node")
    store.selectedIDs = [row.id]
    store.selectedModuleID = "simulators"
    #expect(store.progress == "Ready · scan this tool")
    #expect(store.selectedIDs.isEmpty)
    await store.requery()
    #expect(store.resultTotal == 0)
    store.selectedModuleID = "node"
    #expect(store.progress == "Scan complete")
    await store.requery()
    #expect(store.resultTotal == 1)
}

@MainActor @Test func sortDirectionAndSearchSummaryFollowTheQuery() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, defaults: defaults, core: CoreEngine())
    #expect(store.selectedModuleID == "node")
    try await queryDemo(store)
    #expect(await store.rows(0..<2).map(\.id) == ["demo-node", "demo-node-2"])
    store.sortAscending = true
    await store.requery()
    #expect(await store.rows(0..<2).map(\.id) == ["demo-node-2", "demo-node"])
    store.sort = .name
    #expect(store.sortAscending)
    await store.requery()
    #expect(await store.rows(0..<2).map(\.title) == ["dashboard", "landing-page"])
    store.search = "landing"
    await store.requery()
    #expect(store.resultTotal == 1)
    #expect(store.summary.diskBytes == 864_000_000)
    #expect(store.summary.reclaimableBytes == 864_000_000)
    store.selectedIDs = ["demo-node", "demo-node-2"]
    await store.refreshSelection()
    #expect(store.selection.count == 2)
    #expect(store.availableActions == [.trash])
}

@MainActor @Test func pagesLoadOnDemandForLargeResultSets() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, demoRows: 50_000, defaults: defaults, core: CoreEngine())
    #expect(store.selectedModuleID == "large")
    try await queryDemo(store)
    #expect(store.resultTotal == 10_000)
    #expect(store.row(at: 9_999) == nil)
    store.prefetch(9_999)
    for _ in 0..<200 where store.row(at: 9_999) == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(store.row(at: 9_999) != nil)
    #expect(store.row(at: 0) == nil)
    store.selectedModuleID = "overview"
    await store.requery()
    #expect(store.resultTotal == 50_000)
    #expect(store.overview.findings == 50_000)
}

@MainActor @Test func commandClickTogglesAndShiftClickSelectsAnEligibleRange() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, demoRows: 5_000, defaults: defaults, core: CoreEngine())
    try await queryDemo(store)
    let rows = await store.rows(0..<40)
    let eligible = rows.filter(\.eligible)
    let first = try #require(eligible.first), last = try #require(eligible.last)
    let firstIndex = try #require(rows.firstIndex(of: first)), lastIndex = try #require(rows.firstIndex(of: last))

    store.click(first, at: firstIndex, .plain)
    #expect(store.inspectedID == first.id)
    #expect(store.selectedIDs.isEmpty)

    store.click(first, at: firstIndex, .toggle)
    #expect(store.selectedIDs == [first.id])

    store.click(last, at: lastIndex, .extend)
    for _ in 0..<200 where store.selectedIDs.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
    let range = Set(rows[firstIndex...lastIndex].filter(\.eligible).map(\.id))
    #expect(store.selectedIDs == range)

    store.click(first, at: firstIndex, .toggle)
    #expect(!store.selectedIDs.contains(first.id))
    if let blocked = rows.first(where: { !$0.eligible }) {
        store.click(blocked, at: rows.firstIndex(of: blocked)!, .toggle)
        #expect(!store.selectedIDs.contains(blocked.id))
    }
}

@MainActor @Test func keyboardMovesTheCursorAndSelectsAllOrNothing() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, demoRows: 5_000, defaults: defaults, core: CoreEngine())
    try await queryDemo(store)
    let rows = await store.rows(0..<3)
    #expect(await store.moveCursor(by: 1, extend: false) == 0)
    #expect(store.inspectedID == rows[0].id)
    #expect(await store.moveCursor(by: -1, extend: false) == 0)
    #expect(await store.moveCursor(by: 2, extend: true) == 2)
    #expect(store.inspectedID == rows[2].id)
    for _ in 0..<200 where store.selectedIDs.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(store.selectedIDs == Set(rows.filter(\.eligible).map(\.id)))

    #expect(store.selectionState == .partial)
    store.deselectAll()
    #expect(store.selectedIDs.isEmpty)
    #expect(store.selectionState == .empty)
    store.toggleSelectAll()
    let eligible = await store.rows(0..<store.resultTotal).filter(\.eligible).count
    #expect(store.eligibleTotal == eligible)
    for _ in 0..<200 where store.selectedIDs.count < eligible { try await Task.sleep(for: .milliseconds(10)) }
    #expect(store.selectedIDs.count == eligible)
    #expect(store.selectionState == .all)
    store.toggleSelectAll()
    #expect(store.selectedIDs.isEmpty)
}

@MainActor @Test func demoStartsWithLoadedInspectorDetails() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, defaults: defaults, core: CoreEngine())
    try await queryDemo(store)
    for _ in 0..<200 where store.inspected == nil { try await Task.sleep(for: .milliseconds(10)) }
    let finding = try #require(store.inspected)
    #expect(finding.id == "demo-node")
    #expect(finding.value("Package manager") == "pnpm")
}

@MainActor @Test func overviewOffersRecommendedFixesThatOpenAReview() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, defaults: defaults, core: CoreEngine())
    store.selectedModuleID = "overview"
    try await queryDemo(store)
    await store.refreshOverview()
    // Rebuildable project dependencies are offered; duplicate copies require individual review.
    #expect(!store.recommendations.contains { $0.moduleID == "duplicates" })
    let fix = try #require(store.recommendations.first { $0.id == "idle-dependencies" })
    #expect(fix.count == fix.ids.count && fix.bytes > 0)
    #expect(store.recommendedBytes >= fix.bytes)
    store.review(fix)
    #expect(store.selectedIDs == Set(fix.ids))
    for _ in 0..<200 where store.review == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(store.review?.kind == .trash)
    #expect(store.scanPlace == .wholeMac)
}

@MainActor @Test func backReturnsToThePageThatWasOpenBefore() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, defaults: defaults, core: CoreEngine())
    #expect(store.selectedModuleID == "node")
    #expect(!store.canGoBack)
    store.selectedModuleID = "overview"
    store.selectedModuleID = "simulators"
    #expect(store.canGoBack)
    #expect(store.backLabel == "Back to Overview")
    store.goBack()
    #expect(store.selectedModuleID == "overview")
    #expect(store.backLabel.hasPrefix("Back to "))
    store.goBack()
    #expect(store.selectedModuleID == "node")
    #expect(!store.canGoBack)
    // A tool that was turned off is not a page to return to.
    store.selectedModuleID = "simulators"
    store.selectedModuleID = "overview"
    store.disabledModules = ["simulators"]
    store.goBack()
    #expect(store.selectedModuleID == "node")
}

@MainActor @Test func storageExplorerOpensFoldersAndGoesBack() async throws {
    let fixture = try Fixture(); defer { fixture.clean() }
    try fixture.write("outer/inner/deep.txt")
    try fixture.write("outer/side.txt")
    try fixture.write("top.txt")
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(defaults: defaults, core: CoreEngine(journalPath: fixture.path + "/history.json"))
    store.roots = [fixture.path]
    store.scanPlace = .folders
    store.selectedModuleID = "storage"
    let top = (fixture.path as NSString).lastPathComponent
    #expect(store.storageCrumbs == [top])
    #expect(!store.canBrowseBack)

    store.browse(fixture.path + "/outer")
    try await waitForScan(store)
    store.browse(fixture.path + "/outer/inner", from: "storage:" + fixture.path + "/outer/inner")
    try await waitForScan(store)
    #expect(store.storageCrumbs == [top, "outer", "inner"])
    #expect(store.backLabel == "Back to outer")
    await store.requery()
    #expect(await store.rows(0..<store.resultTotal).map(\.title) == ["deep.txt"])

    // Back goes to the parent folder before it goes to another page. The listing of the
    // parent was kept, so it shows without a new scan, and the folder you left is highlighted.
    store.goBack()
    #expect(!store.isScanning)
    #expect(store.progress == "Scan complete")
    #expect(store.selectedModuleID == "storage")
    #expect(store.storageNavigation == [fixture.path + "/outer"])
    await store.requery()
    #expect(Set(await store.rows(0..<store.resultTotal).map(\.title)) == ["inner", "side.txt"])
    let inner = try #require(await store.rows(0..<store.resultTotal).first { $0.title == "inner" })
    #expect(store.inspectedID == inner.id)
    #expect(store.scrollRequest != nil)

    store.browse(fixture.path + "/outer/inner")
    try await waitForScan(store)
    store.browseTo(depth: 0)
    try await waitForScan(store)
    #expect(store.storageNavigation.isEmpty)
    #expect(!store.canBrowseBack)
    await store.requery()
    #expect(await store.rows(0..<store.resultTotal).map(\.title).contains("outer"))
}

@MainActor @Test func reviewLeavesOutTheItemsThatWereUnticked() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, defaults: defaults, core: CoreEngine())
    try await queryDemo(store)
    store.selectedIDs = ["demo-node", "demo-node-2"]
    store.reviewSelection(.trash)
    for _ in 0..<200 where store.review == nil { try await Task.sleep(for: .milliseconds(10)) }
    var draft = try #require(store.review)
    // Largest first, whatever the order of the selection.
    #expect(draft.items.map(\.id) == ["demo-node", "demo-node-2"])
    #expect(draft.count == 2 && draft.unlisted == 0)
    let all = draft.bytes

    store.setReviewItem("demo-node", included: false)
    for _ in 0..<200 where store.review?.bytes == all { try await Task.sleep(for: .milliseconds(10)) }
    draft = try #require(store.review)
    #expect(draft.includedIDs == ["demo-node-2"])
    #expect(draft.count == 1)
    #expect(draft.bytes == 864_000_000)
    // The selection in the list does not change until the action runs.
    #expect(store.selectedIDs == ["demo-node", "demo-node-2"])

    store.setReviewItem("not-in-the-review", included: false)
    #expect(store.review?.excluded == ["demo-node"])
    store.setReviewItems(included: false)
    #expect(store.review?.count == 0)
    #expect(store.review?.includedIDs.isEmpty == true)
    store.setReviewItems(included: true)
    #expect(store.review?.includedIDs.count == 2)
    #expect(store.review?.bytes == all)
}

@MainActor @Test func eachPageKeepsItsSelectionSearchFiltersAndSort() async throws {
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(demo: true, defaults: defaults, core: CoreEngine())
    try await queryDemo(store)
    store.selectedIDs = ["demo-node"]
    store.search = "dash"; store.sizeFilter = .large; store.sort = .name
    #expect(store.hasFilters)

    store.selectedModuleID = "orphans"
    #expect(store.selectedIDs.isEmpty && store.search.isEmpty && store.sizeFilter == .all && !store.hasFilters)
    // Processes have no size on disk; files have no CPU use.
    #expect(store.sortOptions == [.cpu, .name])
    #expect(store.sort == .cpu && !store.sortAscending)

    store.selectedModuleID = "node"
    #expect(store.selectedIDs == ["demo-node"])
    #expect(store.search == "dash" && store.sizeFilter == .large)
    #expect(store.sort == .name && store.sortAscending)
    #expect(store.sortOptions == [.size, .name, .lastUsed])
    store.clearFilters()
    #expect(!store.hasFilters && store.selectedIDs == ["demo-node"])
}

@MainActor @Test func protectAndIgnoreSayWhatChangedAndCanBeUndone() async throws {
    let fixture = try Fixture(); defer { fixture.clean() }
    let kept = try fixture.write("keep/file.txt")
    let defaults = try #require(UserDefaults(suiteName: "org.cleanyourmac.test." + UUID().uuidString))
    let store = AppStore(defaults: defaults, core: CoreEngine(journalPath: fixture.path + "/history.json"))
    store.roots = [fixture.path]
    store.scanPlace = .folders
    #expect(store.notice == nil)

    store.selectedIDs = ["row"]
    store.protect(path: kept, id: "row")
    #expect(store.exclusions == [kept])
    #expect(store.selectedIDs.isEmpty)
    #expect(store.notice?.message.contains("file.txt") == true)
    #expect(store.notice?.undoTitle == "Unprotect")
    await store.undoNotice()
    #expect(store.exclusions.isEmpty)
    #expect(store.notice?.undoTitle == nil)

    let names = store.ignoredNames
    store.ignore(processName: "fixture-daemon", id: "row")
    #expect(store.ignoredNames.contains("fixture-daemon"))
    #expect(store.notice?.undoTitle == "Undo")
    await store.undoNotice()
    #expect(store.ignoredNames == names)
    #expect(store.notice == nil)
}

@Test func activityGroupsTheRowsOfOneAction() throws {
    func row(_ action: String, _ seconds: Double) throws -> ActionResult {
        let json = #"{"id":"\#(UUID().uuidString)","date":\#(seconds),"title":"item","action":"\#(action)","outcome":"applied","message":"done"}"#
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(ActionResult.self, from: Data(json.utf8))
    }
    // Newest first, as Activity lists them: three items of one Trash action, a later
    // Terminate, and an earlier Trash action.
    let rows = [try row("terminate", 2_000), try row("trash", 1_009), try row("trash", 1_005), try row("trash", 1_001), try row("trash", 900)]
    let groups = ActivityGroup.grouped(rows)
    #expect(groups.map(\.rows.count) == [1, 3, 1])
    #expect(groups.map(\.action) == [.terminate, .trash, .trash])
    #expect(groups[1].id == rows[1].id)
    #expect(ActivityGroup.grouped([]).isEmpty)
}

@Test func diskBreakdownSplitsUsedSpaceWithoutOvercounting() throws {
    let disk = DiskSpace(total: 1_000, available: 200, availableForImportantUsage: 250)
    #expect(disk.used == 800 && disk.purgeable == 50)
    let parts = disk.breakdown(found: 300, ready: 120)
    #expect(parts.map(\.bytes) == [120, 180, 50, 450, 200])
    #expect(parts.dropLast().reduce(0) { $0 + $1.bytes } == disk.used)
    // Findings larger than the disk (overlapping volumes, stale totals) are capped by what is used.
    let capped = disk.breakdown(found: 5_000, ready: 900)
    #expect(capped.map(\.bytes) == [800, 0, 0, 0, 200])
}
