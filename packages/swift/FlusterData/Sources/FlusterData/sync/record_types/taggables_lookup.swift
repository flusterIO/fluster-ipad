//
//  taggables_lookup.swift
//  FlusterData
//
//  Tags, subjects and topics travel by name. These find the local model with that
//  name (ignoring case, as their unique `caseInsensitive` attribute does) or create it.
//

import Foundation
import SwiftData

@MainActor
enum TaggablesLookup {
  static func tag(named value: String, in context: ModelContext) throws -> TagModel {
    if let existing = try TagModel.fetchFirst(value: value, in: context) {
      return existing
    }
    let tag = TagModel(value: value)
    context.insert(tag)
    return tag
  }

  static func subject(named value: String, in context: ModelContext) throws -> SubjectModel {
    let target = value.lowercased()
    var descriptor = FetchDescriptor<SubjectModel>(
      predicate: #Predicate { $0.caseInsensitive == target })
    descriptor.fetchLimit = 1
    if let existing = try context.fetch(descriptor).first {
      return existing
    }
    let subject = SubjectModel(value: value)
    context.insert(subject)
    return subject
  }

  static func topic(named value: String, in context: ModelContext) throws -> TopicModel {
    let target = value.lowercased()
    var descriptor = FetchDescriptor<TopicModel>(
      predicate: #Predicate { $0.caseInsensitive == target })
    descriptor.fetchLimit = 1
    if let existing = try context.fetch(descriptor).first {
      return existing
    }
    let topic = TopicModel(value: value)
    context.insert(topic)
    return topic
  }
}
