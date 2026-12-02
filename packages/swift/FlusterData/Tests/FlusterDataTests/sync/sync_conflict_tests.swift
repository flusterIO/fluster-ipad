//
//  sync_conflict_tests.swift
//  FlusterDataTests
//
//  Both devices change the same thing before they sync. The newer change wins, the
//  devices end up agreeing, and no note text is ever lost.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("Sync conflicts")
struct SyncConflictTests {
  private let devices: TwoDevices
  private var mac: SyncDevice { devices.mac }
  private var ipad: SyncDevice { devices.ipad }

  init() throws {
    devices = try TwoDevices()
  }

  /// A note both devices have, already in sync.
  private func sharedNote(_ body: String = "original") throws -> NoteModel {
    let note = try mac.createNote(body: body)
    try devices.settle()
    return note
  }

  private func conflictCopies(on device: SyncDevice) throws -> [NoteModel] {
    try device.notes().filter { $0.tags.contains { $0.value == NoteSync.conflictTag } }
  }

  @Test func theNewerEditWinsAndTheOlderIsKeptAsACopy() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    try mac.edit(note, body: "the Mac's edit")
    devices.advanceClocks()
    try ipad.edit(try #require(try ipad.note(note.id)), body: "the iPad's later edit")

    try devices.settle()

    for device in [mac, ipad] {
      #expect(try device.note(note.id)?.markdown.body == "the iPad's later edit", "\(device.name)")
      let copies = try conflictCopies(on: device)
      #expect(copies.map(\.markdown.body) == ["the Mac's edit"], "\(device.name)")
      #expect(try device.notes().count == 2, "\(device.name)")
    }
  }

  @Test func theLocalEditWinsWhenItsNewer() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    try ipad.edit(try #require(try ipad.note(note.id)), body: "the iPad's edit")
    devices.advanceClocks()
    try mac.edit(note, body: "the Mac's later edit")

    // The iPad syncs first, so the Mac receives the older edit while holding a newer one.
    try ipad.sync()
    try FakeCloud.deliver(from: ipad, to: mac)
    try devices.settle()

    for device in [mac, ipad] {
      #expect(try device.note(note.id)?.markdown.body == "the Mac's later edit", "\(device.name)")
      #expect(try conflictCopies(on: device).map(\.markdown.body) == ["the iPad's edit"], "\(device.name)")
    }
  }

  @Test func aMetadataOnlyConflictMakesNoCopy() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    note.bookmarked = true
    note.utime = mac.clock.now
    devices.advanceClocks()
    let ipadNote = try #require(try ipad.note(note.id))
    ipadNote.subject = try TaggablesLookup.subject(named: "Physics", in: ipad.context)
    ipadNote.utime = ipad.clock.now

    try devices.settle()

    for device in [mac, ipad] {
      #expect(try conflictCopies(on: device).isEmpty, "\(device.name)")
      #expect(try device.note(note.id)?.subject?.value == "Physics", "\(device.name)")
    }
  }

  @Test func anEditBeatsADeletion() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    try mac.delete(note)
    try ipad.edit(try #require(try ipad.note(note.id)), body: "edited while the Mac deleted it")

    try devices.settle()

    for device in [mac, ipad] {
      #expect(
        try device.note(note.id)?.markdown.body == "edited while the Mac deleted it", "\(device.name)")
    }
  }

  @Test func anEditBeatsADeletionWhicheverSyncsFirst() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    let ipadNote = try #require(try ipad.note(note.id))
    try ipad.edit(ipadNote, body: "edited")
    try mac.delete(note)

    try ipad.sync()
    try FakeCloud.deliver(from: ipad, to: mac)
    try devices.settle()

    for device in [mac, ipad] {
      #expect(try device.note(note.id)?.markdown.body == "edited", "\(device.name)")
    }
  }

  @Test func bothDeletingIsFine() throws {
    let note = try sharedNote()
    try mac.delete(note)
    try ipad.delete(try #require(try ipad.note(note.id)))
    try devices.settle()
    #expect(try mac.notes().isEmpty)
    #expect(try ipad.notes().isEmpty)
  }

  @Test func conflictCopiesThemselvesSyncAndSettle() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    try mac.edit(note, body: "a")
    try ipad.edit(try #require(try ipad.note(note.id)), body: "b")
    try devices.settle()

    #expect(try mac.notes().count == try ipad.notes().count)
    #expect(try mac.sync().isEmpty)
    #expect(try ipad.sync().isEmpty)
  }

  /// The winner is the text edited last, not the text synced last. Here the iPad edits
  /// early while offline, the Mac edits hours later, and the iPad happens to sync first.
  @Test func theEditTimeDecidesNotTheSyncTime() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    try ipad.edit(try #require(try ipad.note(note.id)), body: "the iPad's morning edit, offline")
    devices.advanceClocks(by: 3 * 3600)
    try mac.edit(note, body: "the Mac's afternoon edit")
    devices.advanceClocks(by: 5 * 3600)

    try ipad.sync()
    try FakeCloud.deliver(from: ipad, to: mac)
    try devices.settle()

    for device in [mac, ipad] {
      #expect(try device.note(note.id)?.markdown.body == "the Mac's afternoon edit", "\(device.name)")
      #expect(
        try conflictCopies(on: device).map(\.markdown.body) == ["the iPad's morning edit, offline"],
        "\(device.name)")
    }
  }

  /// Both devices upload before either receives the other's change, and CloudKit keeps
  /// only one of the two. The device whose upload was replaced must notice, not quietly
  /// accept the other version.
  @Test(arguments: [true, false])
  func simultaneousUploadsLoseNothing(macUploadsLast: Bool) throws {
    let note = try sharedNote()
    devices.advanceClocks()
    try mac.edit(note, body: "the Mac's edit")
    devices.advanceClocks()
    try ipad.edit(try #require(try ipad.note(note.id)), body: "the iPad's later edit")

    // Both upload, the later one a moment after the other, so CloudKit keeps it.
    let (first, last) = macUploadsLast ? (ipad, mac) : (mac, ipad)
    try first.sync()
    last.clock.advance()
    try last.sync()
    try FakeCloud.exchange(mac, ipad)
    try devices.settle()

    for device in [mac, ipad] {
      #expect(try device.note(note.id)?.markdown.body == "the iPad's later edit", "\(device.name)")
      #expect(try conflictCopies(on: device).map(\.markdown.body) == ["the Mac's edit"], "\(device.name)")
    }
  }

  @Test(arguments: [true, false])
  func simultaneousDeleteAndEditKeepTheEdit(deletionUploadsLast: Bool) throws {
    let note = try sharedNote()
    devices.advanceClocks()
    let ipadNote = try #require(try ipad.note(note.id))
    try ipad.edit(ipadNote, body: "edited")
    try mac.delete(note)

    let (first, last) = deletionUploadsLast ? (ipad, mac) : (mac, ipad)
    try first.sync()
    last.clock.advance()
    try last.sync()
    try FakeCloud.exchange(mac, ipad)
    try devices.settle()

    for device in [mac, ipad] {
      #expect(try device.note(note.id)?.markdown.body == "edited", "\(device.name)")
    }
  }

  /// Edits stamped with the exact same time still produce one agreed winner.
  @Test func anExactTieStillAgrees() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    try mac.edit(note, body: "from the Mac")
    try ipad.edit(try #require(try ipad.note(note.id)), body: "from the iPad")

    try devices.settle()

    let macBody = try #require(try mac.note(note.id)).markdown.body
    #expect(try ipad.note(note.id)?.markdown.body == macBody)
    #expect(["from the Mac", "from the iPad"].contains(macBody))
    let loser = macBody == "from the Mac" ? "from the iPad" : "from the Mac"
    for device in [mac, ipad] {
      #expect(try conflictCopies(on: device).map(\.markdown.body) == [loser], "\(device.name)")
    }
  }

  /// Both devices writing the same text at once isn't a conflict worth a copy.
  @Test func simultaneousIdenticalEditsMakeNoCopy() throws {
    let note = try sharedNote()
    devices.advanceClocks()
    try mac.edit(note, body: "same")
    try ipad.edit(try #require(try ipad.note(note.id)), body: "same")
    try mac.sync()
    ipad.clock.advance()
    try ipad.sync()
    try FakeCloud.exchange(mac, ipad)
    try devices.settle()

    for device in [mac, ipad] {
      #expect(try conflictCopies(on: device).isEmpty, "\(device.name)")
      #expect(try device.note(note.id)?.markdown.body == "same", "\(device.name)")
    }
  }

  /// A normal back-and-forth, one device editing after the other has synced, is never
  /// mistaken for a conflict, even when CloudKit skips intermediate versions.
  @Test func takingTurnsIsNotAConflict() throws {
    let note = try sharedNote()
    for round in 1...3 {
      devices.advanceClocks()
      try mac.edit(note, body: "Mac \(round)a")
      try mac.sync()
      devices.advanceClocks()
      try mac.edit(note, body: "Mac \(round)b")  // Only this version reaches the iPad.
      try mac.sync()
      try FakeCloud.deliver(from: mac, to: ipad)
      #expect(try ipad.sync().conflicts == 0)

      devices.advanceClocks()
      let ipadNote = try #require(try ipad.note(note.id))
      try ipad.edit(ipadNote, body: "iPad \(round)a")
      try ipad.sync()
      devices.advanceClocks()
      try ipad.edit(ipadNote, body: "iPad \(round)b")
      try ipad.sync()
      try FakeCloud.deliver(from: ipad, to: mac)
      #expect(try mac.sync().conflicts == 0)
    }
    try devices.settle()
    #expect(note.markdown.body == "iPad 3b")
    #expect(try conflictCopies(on: mac).isEmpty)
    #expect(try conflictCopies(on: ipad).isEmpty)
  }

  @Test func aDrawingConflictKeepsTheNewerDrawing() throws {
    let note = try mac.createNote(body: "paper")
    let page = PaperModel(markup: Data([0]), pageIndex: 0)
    note.paper = [page]
    try devices.settle()

    devices.advanceClocks()
    page.markup = Data([1])
    page.utime = mac.clock.now
    devices.advanceClocks()
    let ipadPage = try #require(try PaperSync.model(withID: page.id, in: ipad.context))
    ipadPage.paper.markup = Data([2])
    ipadPage.paper.utime = ipad.clock.now

    try devices.settle()
    #expect(page.markup == Data([2]))
    #expect(ipadPage.paper.markup == Data([2]))
  }
}
