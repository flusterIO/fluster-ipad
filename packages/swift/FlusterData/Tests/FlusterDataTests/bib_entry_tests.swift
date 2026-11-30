//
//  bib_entry_tests.swift
//  FlusterDataTests
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("BibEntryModel")
struct BibEntryTests {
  @Test func derivesCitationKeyAndTitleFromBibtex() {
    let entry = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    #expect(entry.citationKey == "einstein1905")
    #expect(entry.title.localizedCaseInsensitiveContains("electrodynamics"))
  }

  @Test func changingDataRederivesFieldsAndBumpsUtime() {
    let entry = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    entry.utime = .distantPast

    entry.data = Fixtures.einsteinBibtex
    #expect(entry.utime == .distantPast, "Setting identical data is a no-op")

    entry.data = Fixtures.poundRebkaBibtex
    #expect(entry.citationKey == "PoundRebka")
    #expect(entry.title.localizedCaseInsensitiveContains("photons"))
    #expect(entry.utime > .distantPast)
  }

  @Test func upsertUpdatesTheExistingEntryForACitationKey() throws {
    let store = try TestStore.inMemory()
    let first = try BibEntryModel.upsert(data: Fixtures.einsteinBibtex, in: store.context)
    try store.context.save()

    let edited = Fixtures.einsteinBibtex.replacingOccurrences(of: "1905", with: "1906")
      .replacingOccurrences(of: "einstein1906", with: "einstein1905")
    let second = try BibEntryModel.upsert(data: edited, in: store.context)
    try store.context.save()

    #expect(first === second)
    #expect(try store.count(BibEntryModel.self) == 1)
    #expect(second.data.contains("1906"))
    #expect(
      try BibEntryModel.fetchFirst(citationKey: "einstein1905", in: store.context) === first)
  }

  @Test func formattedCitationIsCachedAndUpdatedInPlace() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Fixtures.einsteinBibtex, in: store.context)

    let apa = try #require(entry.safelyGetFormatted(activeCslFormat: .apa))
    let apaAgain = try #require(entry.safelyGetFormatted(activeCslFormat: .apa))
    #expect(apa === apaAgain)
    try store.context.save()

    let ieee = try #require(entry.safelyGetFormatted(activeCslFormat: .ieee))
    try store.context.save()
    #expect(ieee.cslFormatId == EmbeddedCslFileSwift.ieee.rawValue)
    #expect(ieee.bibEntry === entry)
    #expect(try store.count(FormattedCitation.self) == 1)
  }

  @Test func changingDataDropsTheCachedFormattedCitation() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Fixtures.einsteinBibtex, in: store.context)
    _ = entry.safelyGetFormatted(activeCslFormat: .apa)
    try store.context.save()
    #expect(try store.count(FormattedCitation.self) == 1)

    entry.data = Fixtures.poundRebkaBibtex
    try store.context.save()
    #expect(try store.count(FormattedCitation.self) == 0)
    #expect(
      entry.safelyGetFormatted(activeCslFormat: .apa)?.formattedPlainText.localizedCaseInsensitiveContains("photons") == true)
  }

  @Test func deletingAnEntryDeletesItsFormattedCitation() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Fixtures.einsteinBibtex, in: store.context)
    _ = entry.safelyGetFormatted(activeCslFormat: .apa)
    try store.context.save()

    store.context.delete(entry)
    try store.context.save()
    #expect(try store.count(FormattedCitation.self) == 0)
  }

  // MARK: - PDF link

  @Test func attachingAPdfSetsBothSides() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Fixtures.einsteinBibtex, in: store.context)
    let pdf = PdfModel(data: Fixtures.pdf(pages: 1), fileName: "einstein.pdf")
    store.context.insert(pdf)
    entry.utime = .distantPast

    entry.attachPdf(pdf)
    try store.context.save()

    #expect(entry.pdf === pdf)
    #expect(pdf.bibEntry === entry)
    #expect(entry.utime > .distantPast)
  }

  @Test func deletingThePdfUnlinksTheEntry() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Fixtures.einsteinBibtex, in: store.context)
    let pdf = PdfModel(data: Fixtures.pdf(pages: 1))
    store.context.insert(pdf)
    entry.attachPdf(pdf)
    try store.context.save()

    store.context.delete(pdf)
    try store.context.save()

    #expect(entry.pdf == nil)
    #expect(try store.count(BibEntryModel.self) == 1)
  }

  @Test func deletingTheEntryKeepsThePdf() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Fixtures.einsteinBibtex, in: store.context)
    let pdf = PdfModel(data: Fixtures.pdf(pages: 1))
    store.context.insert(pdf)
    entry.attachPdf(pdf)
    try store.context.save()

    store.context.delete(entry)
    try store.context.save()

    #expect(try store.count(PdfModel.self) == 1)
    #expect(pdf.bibEntry == nil)
  }

  @Test func detachingAndReattachingNeverDuplicatesThePdf() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Fixtures.einsteinBibtex, in: store.context)
    let pdf = PdfModel(data: Fixtures.pdf(pages: 1))
    store.context.insert(pdf)

    for _ in 0..<3 {
      entry.attachPdf(pdf)
      try store.context.save()
      entry.detachPdf()
      try store.context.save()
    }
    entry.attachPdf(pdf)
    try store.context.save()

    #expect(try store.count(PdfModel.self) == 1)
    #expect(entry.pdf === pdf)
  }
}
