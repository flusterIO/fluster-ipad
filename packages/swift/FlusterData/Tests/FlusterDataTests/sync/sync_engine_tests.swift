//
//  sync_engine_tests.swift
//  FlusterDataTests
//
//  Two simulated devices (a Mac and an iPad) syncing through a fake CloudKit: what the
//  user does on one must show up on the other, exactly once, and stay put.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("Sync between devices")
struct SyncEngineTests {
  private let devices: TwoDevices
  private var mac: SyncDevice { devices.mac }
  private var ipad: SyncDevice { devices.ipad }

  init() throws {
    devices = try TwoDevices()
  }

  // MARK: - Notes

  @Test func aNewNoteAppearsOnTheOtherDevice() throws {
    let note = try mac.createNote(body: "# Hello from the Mac")
    note.bookmarked = true
    note.subject = try TaggablesLookup.subject(named: "Physics", in: mac.context)
    note.topic = try TaggablesLookup.topic(named: "Time", in: mac.context)
    note.tags = [try TaggablesLookup.tag(named: "draft", in: mac.context)]
    try devices.settle()

    let copy = try #require(try ipad.note(note.id))
    #expect(copy.markdown.body == "# Hello from the Mac")
    #expect(copy.bookmarked)
    #expect(copy.subject?.value == "Physics")
    #expect(copy.topic?.value == "Time")
    #expect(copy.tags.map(\.value) == ["draft"])
    #expect(try ipad.notes().count == 1)
  }

  @Test func editsFlowBothWays() throws {
    let note = try mac.createNote(body: "v1")
    try devices.settle()

    devices.advanceClocks()
    try ipad.edit(try #require(try ipad.note(note.id)), body: "v2 from the iPad")
    try devices.settle()
    #expect(try mac.note(note.id)?.markdown.body == "v2 from the iPad")

    devices.advanceClocks()
    try mac.edit(note, body: "v3 from the Mac")
    try devices.settle()
    #expect(try ipad.note(note.id)?.markdown.body == "v3 from the Mac")
  }

  @Test func deletionsFlowBothWays() throws {
    let first = try mac.createNote(body: "first")
    let second = try ipad.createNote(body: "second")
    try devices.settle()
    #expect(try mac.notes().count == 2)
    #expect(try ipad.notes().count == 2)

    try mac.delete(try #require(try mac.note(second.id)))
    try devices.settle()
    #expect(try ipad.note(second.id) == nil)

    try ipad.delete(try #require(try ipad.note(first.id)))
    try devices.settle()
    #expect(try mac.note(first.id) == nil)
    #expect(try mac.notes().isEmpty)

    // The cloud keeps tombstones, so devices that sync later learn of the deletions.
    #expect(try mac.cloudRecord("Note", first.id)?.isTombstone == true)
    #expect(try mac.cloudRecord("Note", second.id)?.isTombstone == true)
  }

  @Test func syncingAgainChangesNothing() throws {
    try mac.createNote(body: "a")
    try ipad.createNote(body: "b")
    try devices.settle()

    #expect(try mac.sync().isEmpty)
    #expect(try ipad.sync().isEmpty)
  }

  @Test func appliedChangesArentSentBack() throws {
    try mac.createNote(body: "a")
    try mac.sync()
    try FakeCloud.deliver(from: mac, to: ipad)

    let report = try ipad.sync()
    #expect(report.applied == 1)
    #expect(report.exported == 0)
  }

  @Test func readingANoteDoesntSyncIt() throws {
    let note = try mac.createNote(body: "a")
    try devices.settle()
    // Opening a note stamps lastRead and the taggables' lastAccess; none of that syncs.
    note.setLastRead()
    #expect(try mac.sync().exported == 0)
  }

  @Test func aDeletedNotesPaperPagesGoWithIt() throws {
    let note = try mac.createNote(body: "with drawings")
    note.paper = [PaperModel(markup: Data([1]), pageIndex: 0), PaperModel(markup: Data([2]), pageIndex: 1)]
    try devices.settle()
    #expect(try ipad.count(PaperModel.self) == 2)

    try mac.delete(note)
    try devices.settle()
    #expect(try ipad.count(PaperModel.self) == 0)
    #expect(try ipad.notes().isEmpty)
  }

  @Test func manyNotesSyncInOnePass() throws {
    for index in 0..<200 {
      try mac.createNote(body: "# Note \(index)")
    }
    try mac.sync()
    try FakeCloud.deliver(from: mac, to: ipad)
    let report = try ipad.sync()
    #expect(report.applied == 200)
    #expect(try ipad.notes().count == 200)
  }

  // MARK: - Paper

  @Test func paperPagesAreAddedEditedAndRemoved() throws {
    let note = try mac.createNote(body: "paper")
    try devices.settle()

    let ipadNote = try #require(try ipad.note(note.id))
    let page = PaperModel(markup: Data([1]), drawing: Data([9]), pageIndex: 0)
    ipadNote.paper.append(page)
    try devices.settle()
    let macPage = try #require(mac.context.fetch(FetchDescriptor<PaperModel>()).first)
    #expect(macPage.id == page.id)
    #expect(macPage.drawing == Data([9]))
    #expect(try mac.note(note.id)?.paper.count == 1)

    devices.advanceClocks()
    page.markup = Data([1, 2, 3])
    page.utime = ipad.clock.now
    try devices.settle()
    #expect(macPage.markup == Data([1, 2, 3]))

    ipadNote.removePaperByPageIndex(pageIndex: 0, modelContext: ipad.context)
    try devices.settle()
    #expect(try mac.count(PaperModel.self) == 0)
  }

  @Test func typingInANoteDoesntReuploadItsDrawings() throws {
    let note = try mac.createNote(body: "v1")
    note.paper = [PaperModel(markup: Data(repeating: 7, count: 10_000), pageIndex: 0)]
    try devices.settle()

    devices.advanceClocks()
    try mac.edit(note, body: "v2")
    let report = try mac.sync()
    #expect(report.exported == 1, "Only the note's text record is written")
  }

  @Test func aPageThatArrivesBeforeItsNoteWaitsForIt() throws {
    let note = try mac.createNote(body: "late note")
    note.paper = [PaperModel(markup: Data([1]), pageIndex: 0)]
    try mac.sync()

    // CloudKit delivers the page first.
    try FakeCloud.deliver(from: mac, to: ipad, only: { $0.modelType == PaperSync.typeName })
    let early = try ipad.sync()
    #expect(early.deferred == 1)
    #expect(try ipad.count(PaperModel.self) == 0)

    try FakeCloud.deliver(from: mac, to: ipad)
    let late = try ipad.sync()
    #expect(late.applied == 2)
    #expect(try ipad.note(note.id)?.paper.count == 1)
  }

  // MARK: - Bibliography

  @Test func citedEntriesSyncWithTheirNotes() throws {
    let entry = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    mac.context.insert(entry)
    let note = try mac.createNote(body: "cites [@einstein1905]")
    note.addCitation(citation: entry, strategy: .userAdded)
    try devices.settle()

    let copy = try #require(try ipad.note(note.id))
    #expect(copy.citations.map(\.id) == [entry.id])
    #expect(try ipad.count(BibEntryModel.self) == 1)
  }

  @Test func aCitationLinksOnceItsEntryArrives() throws {
    let entry = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    mac.context.insert(entry)
    let note = try mac.createNote(body: "cites")
    note.addCitation(citation: entry, strategy: .userAdded)
    try mac.sync()

    try FakeCloud.deliver(from: mac, to: ipad, only: { $0.modelType == NoteSync.typeName })
    try ipad.sync()
    #expect(try ipad.note(note.id)?.citations.isEmpty == true)

    try FakeCloud.deliver(from: mac, to: ipad)
    let report = try ipad.sync()
    #expect(try ipad.note(note.id)?.citations.map(\.id) == [entry.id])
    #expect(report.exported == 0, "Links that arrived from the cloud aren't sent back")
    try devices.settle()
  }

  @Test func theSameReferenceAddedOnBothDevicesBecomesOneEntry() throws {
    mac.context.insert(BibEntryModel(data: Fixtures.einsteinBibtex, notes: []))
    ipad.context.insert(BibEntryModel(data: Fixtures.einsteinBibtex, notes: []))
    try devices.settle()

    #expect(try mac.count(BibEntryModel.self) == 1)
    #expect(try ipad.count(BibEntryModel.self) == 1)
    // Neither device's record may be marked deleted for the other.
    let tombstones = try mac.cloud.all(CKModelRecord.self).filter(\.isTombstone)
    #expect(tombstones.isEmpty)
  }

  @Test func editingAnEntryUpdatesItEverywhere() throws {
    let entry = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    mac.context.insert(entry)
    try devices.settle()

    devices.advanceClocks()
    let edited = Fixtures.einsteinBibtex.replacingOccurrences(of: "Annalen der physik", with: "Annalen")
    let ipadEntry = try #require(try BibEntrySync.model(withID: entry.id, in: ipad.context))
    ipadEntry.data = edited
    ipadEntry.utime = ipad.clock.now
    try devices.settle()
    #expect(entry.data == edited)
  }

  @Test func attachedPdfsSyncWithTheirEntry() throws {
    let pdf = PdfModel(data: Fixtures.pdf(pages: 3), fileName: "einstein.pdf")
    let entry = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    mac.context.insert(pdf)
    mac.context.insert(entry)
    entry.attachPdf(pdf)
    try devices.settle()

    let copy = try #require(try BibEntrySync.model(withID: entry.id, in: ipad.context))
    #expect(copy.pdf?.id == pdf.id)
    #expect(copy.pdf?.pageCount == 3)
  }

  // MARK: - PDF markup

  @Test func pdfMarkupSyncsPageByPage() throws {
    let pdf = PdfModel(data: Fixtures.pdf(pages: 3), fileName: "einstein.pdf")
    mac.context.insert(pdf)
    pdf.setMarkup(
      pageIndex: 1, data: Data("ink".utf8), thumbnail: Data("png".utf8),
      pageSize: CGSize(width: 612, height: 792), indexableText: "E = mc2", in: mac.context,
      now: mac.clock.now)
    try devices.settle()

    let copy = try #require(try PdfSync.model(withID: pdf.id, in: ipad.context))
    let page = try #require(copy.markup(forPage: 1))
    #expect(page.id == PdfMarkupModel.id(pdfId: pdf.id, pageIndex: 1))
    #expect(page.data == Data("ink".utf8))
    #expect(page.thumbnail == Data("png".utf8))
    #expect(page.pageSize == CGSize(width: 612, height: 792))
    #expect(copy.markupIndexableText == "E = mc2")
    #expect(copy.markup(forPage: 0) == nil)
  }

  @Test func clearingPdfMarkupDeletesItEverywhere() throws {
    let pdf = PdfModel(data: Fixtures.pdf(pages: 2), fileName: "einstein.pdf")
    mac.context.insert(pdf)
    pdf.setMarkup(
      pageIndex: 0, data: Data("ink".utf8), thumbnail: nil,
      pageSize: CGSize(width: 612, height: 792), indexableText: nil, in: mac.context,
      now: mac.clock.now)
    try devices.settle()

    devices.advanceClocks()
    pdf.setMarkup(
      pageIndex: 0, data: nil, thumbnail: nil, pageSize: .zero, indexableText: nil,
      in: mac.context)
    try devices.settle()

    let copy = try #require(try PdfSync.model(withID: pdf.id, in: ipad.context))
    #expect(!copy.hasMarkup)
  }

  @Test func savingUnchangedPdfMarkupKeepsItsTime() throws {
    let pdf = PdfModel(data: Fixtures.pdf(pages: 1), fileName: "einstein.pdf")
    mac.context.insert(pdf)
    let first = try #require(
      pdf.setMarkup(
        pageIndex: 0, data: Data("ink".utf8), thumbnail: nil,
        pageSize: CGSize(width: 612, height: 792), indexableText: nil, in: mac.context,
        now: Date(timeIntervalSince1970: 100)))
    pdf.setMarkup(
      pageIndex: 0, data: Data("ink".utf8), thumbnail: nil,
      pageSize: CGSize(width: 612, height: 792), indexableText: nil, in: mac.context,
      now: Date(timeIntervalSince1970: 200))
    #expect(first.utime == Date(timeIntervalSince1970: 100))
    #expect(pdf.markups.count == 1)
  }

  // MARK: - Images

  @Test func imagesSync() throws {
    let image = try ImageModel.save(
      data: Fixtures.image(.png), sourceFormat: .png, name: "diagram", in: mac.context)
    try devices.settle()

    let copy = try #require(try ImageModel.fetchFirst(byName: "diagram", in: ipad.context))
    #expect(copy.id == image.id)
    #expect(copy.data == image.data)
  }

  // MARK: - Seeds

  @Test func seedNotesDontDuplicate() throws {
    // Every new install creates the same seed notes, with the same ids.
    let id = SeedIDs.note(path: "/welcome_to_fluster")
    try mac.createNote(id: id, body: "# Welcome")
    ipad.clock.advance(by: 30)
    try ipad.createNote(id: id, body: "# Welcome")
    try devices.settle()

    #expect(try mac.notes().count == 1)
    #expect(try ipad.notes().count == 1)
  }
}
