//
//  File.swift
//  FlusterData
//
//  Created by Andrew on 3/5/26.
//

import FlatBuffers
import Foundation

extension EditorCitation {
    public func serializeToFlatBufferOffset(_ builder: inout FlatBufferBuilder) -> Offset {
      let htmlOffset = builder.create(string: self.html)
      let citationKeyOffset = builder.create(string: self.citation_key)
      // The url is the citation's link: its web page, or a `fluster-pdf://` link to its PDF.
      // Without it the editor's preview has nothing to open.
      let urlOffset = self.url.map { builder.create(string: $0) } ?? Offset()
      let citationOffset = MdxSerialization_EditorCitationBuffer.createEditorCitationBuffer(
        &builder, citationKeyOffset: citationKeyOffset, htmlOffset: htmlOffset, urlOffset: urlOffset,
        documentIdx: UInt32(self.document_idx))
    return citationOffset
  }
}
