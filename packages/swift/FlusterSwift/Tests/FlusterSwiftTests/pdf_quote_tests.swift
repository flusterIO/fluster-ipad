//
//  pdf_quote_tests.swift
//  FlusterSwiftTests
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import Foundation
import Testing

@testable import FlusterSwift

struct PdfQuoteTests {
  @Test func cleansPdfText() {
    #expect(PdfQuote.cleaned("The ﬁeld equa-\ntions are   non-\nlinear.") == "The field equations are nonlinear.")
    #expect(PdfQuote.cleaned("Navier-\nStokes flow") == "Navier-Stokes flow")
    #expect(PdfQuote.cleaned("First line\nsecond line\n\nNext paragraph") == "First line second line\n\nNext paragraph")
    #expect(PdfQuote.cleaned("  \n \n") == "")
  }

  @Test func pageReferences() {
    #expect(PdfQuote(text: "x", pageIndex: 2, pageLabels: ["769"]).pageReference == "p. 769")
    #expect(PdfQuote(text: "x", pageIndex: 2, pageLabels: ["769", "770"]).pageReference == "pp. 769–770")
  }

  @Test func quotesWithCitationAndPageLink() throws {
    let quote = PdfQuote(text: "First.\n\nSecond.", pageIndex: 2, pageLabels: ["769"])
    let source = quote.conundrumSource(citationKey: "einstein1916", sourceTitle: "GR", pdfId: "abc")
    let link = try #require(FlusterPdfLink.url(pdfId: "abc", page: 2)).absoluteString
    #expect(source == "> First.\n>\n> Second.\n>\n> — [[cite:einstein1916]], [p. 769](\(link))")
    #expect(FlusterPdfLink.page(from: URL(string: link)!) == 2)
  }

  @Test func quotesWithoutACitationKeyUseTheTitle() {
    let quote = PdfQuote(text: "Text.", pageIndex: 0, pageLabels: ["1"])
    let source = quote.conundrumSource(citationKey: nil, sourceTitle: "my_paper", pdfId: "abc")
    #expect(source.hasSuffix("— _my\\_paper_, [p. 1](fluster-pdf://open?id=abc&page=0)"))
  }

  @Test func appendsBlocksWithABlankLine() {
    #expect(NoteInsertionCenter.appending("> q", to: "# Note\n\n") == "# Note\n\n> q\n")
    #expect(NoteInsertionCenter.appending("> q", to: "") == "> q\n")
  }
}
