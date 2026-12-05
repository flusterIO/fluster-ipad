//
//  bibliography_entry_search_result_list_item_view.swift
//  Fluster
//
//  Created by Andrew on 2/18/26.
//

import FlusterBibliography
import FlusterData
import FlusterSwift
import SwiftUI

struct BibliographyEntrySearchResultListItemView: View {
  let item: BibEntryModel
  let abstractLineLimit: Int
  @AppStorage(AppStorageKeys.embeddedCslFile.rawValue) private var cslFile: EmbeddedCslFileSwift =
    .apa
  let toCitation: (BibEntryModel) -> Void
  /// Opens the bibliography editor for the entry. No Edit item when `nil`.
  var toEdit: ((BibEntryModel) -> Void)? = nil
  /// The entry whose PDF picker is open, from the context menu.
  @State private var pdfImportTarget: BibEntryModel?
  /// The entry being deleted, from the context menu. Only deleted if no note uses it.
  @State private var deletionTarget: BibEntryModel?

  var citationData: FormattedCitation? {
    item.safelyGetFormatted(activeCslFormat: cslFile)
  }

  var body: some View {
    if let data = citationData {
      VStack(alignment: .leading) {
        HStack(alignment: .firstTextBaseline) {
          Text(data.formattedPlainText)
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
          BibEntryPdfBadge(entry: item)
        }
        .padding(.horizontal)
        .padding((data.note != nil || data.abstract != nil) ? .top : .vertical)
        if let note = data.note {
          Text(note).font(.footnote)
            .lineLimit(abstractLineLimit)
            .opacity(0.8)
            .padding(.horizontal)
            .padding(.bottom)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let abstract = data.abstract {
          Text(abstract)
            .lineLimit(abstractLineLimit)
            .font(.footnote)
            .opacity(0.8)
            .padding(.horizontal)
            .padding(.bottom)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .frame(maxWidth: .infinity)
      .glassEffect(in: .rect(cornerRadius: 16))
      .onTapGesture {
        self.toCitation(item)
      }
      .contextMenu {
        if let toEdit {
          BibEntryEditButton { toEdit(item) }
          Divider()
        }
        BibEntryPdfMenuItems(entry: item, attach: { pdfImportTarget = item })
        Divider()
        BibEntryDeleteButton { deletionTarget = item }
      }
      .bibEntryPdfImporter(target: $pdfImportTarget)
      .bibEntryDeletion(target: $deletionTarget)
    } else {
      Color.clear
    }
  }
}
