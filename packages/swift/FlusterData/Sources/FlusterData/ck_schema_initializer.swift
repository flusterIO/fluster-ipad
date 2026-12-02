//
//  ck_schema_initializer.swift
//  FlusterData
//
//  DEBUG ONLY. Creates every field of `CKModelRecord` in the CloudKit Development
//  schema, so it can be deployed to Production complete.
//

#if DEBUG
  import CoreData
  import Foundation
  import SwiftData

  extension CKModels {
    public struct SchemaInitializationError: Error, CustomStringConvertible {
      public let description: String
    }

    /// Pushes the full `CKModelRecord` record type to the container's Development
    /// schema, including fields normal use creates only in rare cases: the payload
    /// asset (large images and PDFs), `deletedAt` (tombstones) and `basedOn` (writes
    /// on top of another device's change).
    ///
    /// Uses Core Data's `initializeCloudKitSchema()`, the approach Apple documents for
    /// SwiftData, against a throwaway store so the app's real stores are untouched.
    /// Run it once, from a Debug build, before Deploy Schema Changes. It cannot affect
    /// Production: Debug builds only ever talk to Development.
    public static func initializeDevelopmentSchema(
      containerIdentifier: String = "iCloud.fluster"
    ) throws {
      guard let model = NSManagedObjectModel.makeManagedObjectModel(for: [CKModelRecord.self])
      else {
        throw SchemaInitializationError(
          description: "Could not build a Core Data model for CKModelRecord.")
      }
      let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("FlusterCloudKitSchemaInit-\(UUID().uuidString).store")
      let description = NSPersistentStoreDescription(url: url)
      description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
        containerIdentifier: containerIdentifier)
      description.shouldAddStoreAsynchronously = false

      let container = NSPersistentCloudKitContainer(
        name: "FlusterCloudKit", managedObjectModel: model)
      container.persistentStoreDescriptions = [description]

      final class ErrorBox: @unchecked Sendable { var error: (any Error)? }
      let box = ErrorBox()
      // Synchronous: `shouldAddStoreAsynchronously` is false.
      container.loadPersistentStores { _, error in box.error = error }
      if let error = box.error { throw error }

      try container.initializeCloudKitSchema()

      let coordinator = container.persistentStoreCoordinator
      for store in coordinator.persistentStores {
        try coordinator.remove(store)
      }
    }
  }
#endif
