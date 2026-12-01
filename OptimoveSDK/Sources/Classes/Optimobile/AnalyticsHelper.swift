//  Copyright © 2022 Optimove. All rights reserved.

import CoreData
import Foundation
import OptimoveCore

class KSEventModel: NSManagedObject {
    @NSManaged var uuid: String
    @NSManaged var userIdentifier: String
    @NSManaged var happenedAt: NSNumber
    @NSManaged var eventType: String
    @NSManaged var properties: Data?
}

typealias SyncCompletedBlock = (Error?) -> Void

final class AnalyticsHelper {
    let eventsHttpClient: KSHttpClient
    private var analyticsContext: NSManagedObjectContext?
    private var migrationAnalyticsContext: NSManagedObjectContext?
    private var finishedInitializationToken: NSObjectProtocol?
    private let serialQueue : DispatchQueue

    // MARK: Initialization

    /// - Parameter storeUrlOverride: Test-only hook to point the analytics store at a
    ///   caller-controlled file instead of the app/shared-container path resolved by
    ///   `initContext()`. When set, legacy-database migration is skipped since it only
    ///   applies to the real on-device paths. Leave `nil` in production.
    /// - Parameter syncQoS: QoS of the queue events are synced on. Production keeps the
    ///   default, `.utility`: syncing analytics must not compete with the host app. Tests
    ///   raise it, because they block on that work, and on a loaded machine utility-QoS
    ///   work can sit unscheduled for a long time while higher-QoS work keeps running.
    init(httpClient: KSHttpClient, storeUrlOverride: URL? = nil, syncQoS: DispatchQoS.QoSClass = .utility) {
        analyticsContext = nil
        migrationAnalyticsContext = nil
        serialQueue = DispatchQueue(label: "com.optimove.optimobile.serial-q", target: .global(qos: syncQoS))

        eventsHttpClient = httpClient

        initContext(storeUrlOverride: storeUrlOverride)

        finishedInitializationToken = NotificationCenter.default
            .addObserver(forName: .optimobileInializationFinished, object: nil, queue: nil) { [weak self] notification in
                DispatchQueue.global().async {
                    guard let self = self else { return }
                    self.flushEvents()
                }
                Logger.debug("Notification \(notification.name.rawValue) was processed")
            }
    }

    deinit {
        eventsHttpClient.invalidateSessionCancellingTasks(false)
    }

    func flushEvents() {
        if migrationAnalyticsContext != nil {
            syncEvents(context: migrationAnalyticsContext)
        }
        syncEvents(context: analyticsContext)
    }

    private func getMainStoreUrl(appGroupExists: Bool) -> URL? {
        if !appGroupExists {
            return getAppDbUrl()
        }

        return getSharedDbUrl()
    }

    private func getAppDbUrl() -> URL? {
        let docsUrl = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).last
        let appDbUrl = URL(string: "KAnalyticsDb.sqlite", relativeTo: docsUrl)

        return appDbUrl
    }

    private func getSharedDbUrl() -> URL? {
        let sharedContainerPath: URL? = AppGroupsHelper.getSharedContainerPath()
        if sharedContainerPath == nil {
            return nil
        }

        return URL(string: "KAnalyticsDbShared.sqlite", relativeTo: sharedContainerPath)
    }

    private func initContext(storeUrlOverride: URL? = nil) {
        if let storeUrlOverride = storeUrlOverride {
            analyticsContext = getManagedObjectContext(storeUrl: storeUrlOverride)
            return
        }

        let appDbUrl = getAppDbUrl()
        let appDbExists = appDbUrl == nil ? false : FileManager.default.fileExists(atPath: appDbUrl!.path)
        let appGroupExists = AppGroupsHelper.isKumulosAppGroupDefined()

        let storeUrl = getMainStoreUrl(appGroupExists: appGroupExists)

        if appGroupExists, appDbExists {
            migrationAnalyticsContext = getManagedObjectContext(storeUrl: appDbUrl)
        }

        analyticsContext = getManagedObjectContext(storeUrl: storeUrl)
    }

    private func getManagedObjectContext(storeUrl: URL?) -> NSManagedObjectContext? {
        let objectModel = getCoreDataModel()
        let storeCoordinator = NSPersistentStoreCoordinator(managedObjectModel: objectModel)
        let opts = [NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true]

        do {
            try storeCoordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: storeUrl, options: opts)
        } catch {
            print("Failed to set up persistent store: " + error.localizedDescription)
            return nil
        }

        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.performAndWait {
            context.persistentStoreCoordinator = storeCoordinator
        }

        return context
    }

    // MARK: Event Tracking

    func trackEvent(eventType: String, properties: [String: Any]?, immediateFlush: Bool) {
        trackEvent(eventType: eventType, atTime: Date(), properties: properties, immediateFlush: immediateFlush)
    }

    func trackEvent(eventType: String, atTime: Date, properties: [String: Any]?, immediateFlush: Bool, onSyncComplete: SyncCompletedBlock? = nil) {
        if eventType == "" || (properties != nil && !JSONSerialization.isValidJSONObject(properties as Any)) {
            print("Ignoring invalid event with empty type or non-serializable properties")
            return
        }

        let work = {
            guard let context = self.analyticsContext else {
                print("No context, aborting")
                return
            }

            guard let entity = NSEntityDescription.entity(forEntityName: "Event", in: context) else {
                print("Can't create entity, aborting")
                return
            }

            let event = KSEventModel(entity: entity, insertInto: nil)

            event.uuid = UUID().uuidString.lowercased()
            event.happenedAt = NSNumber(value: Int64(atTime.timeIntervalSince1970 * 1000))
            event.eventType = eventType
            event.userIdentifier = OptimobileHelper.currentUserIdentifier

            if properties != nil {
                let propsJson = try? JSONSerialization.data(withJSONObject: properties as Any, options: JSONSerialization.WritingOptions(rawValue: 0))

                event.properties = propsJson
            }

            context.insert(event)
            do {
                try context.save()

                if immediateFlush {
                    self.syncEvents(context: self.analyticsContext, onSyncComplete)
                }
            } catch {
                print("Failed to record event")
                print(error)
            }
        }

        analyticsContext?.perform(work)
    }

    private func syncEvents(context: NSManagedObjectContext?, _ onSyncComplete: SyncCompletedBlock? = nil) {
        self.serialQueue.async {
            self.syncEventsImpl(context: context, onSyncComplete)
        }
    }

    private func syncEventsImpl(context: NSManagedObjectContext?, _ onSyncComplete: SyncCompletedBlock? = nil) {
        context?.performAndWait {
            let results = fetchNextUserEventsBatch(context)

            if results.count == 0 {
                onSyncComplete?(nil)

                if context === migrationAnalyticsContext {
                    removeAppDatabase()
                }
            } else if results.count > 0 {
                let batchUserId = results.first?.userIdentifier
                syncEventsBatch(context, batchUserId: batchUserId, events: results, onSyncComplete)
                return
            }
        }
    }

    private func removeAppDatabase() {
        if migrationAnalyticsContext == nil {
            return
        }

        guard let persStoreCoord = migrationAnalyticsContext!.persistentStoreCoordinator else {
            return
        }

        guard let store = persStoreCoord.persistentStores.last else {
            return
        }

        let storeUrl = persStoreCoord.url(for: store)

        migrationAnalyticsContext!.performAndWait {
            migrationAnalyticsContext!.reset()
            do {
                try persStoreCoord.remove(store)
                try FileManager.default.removeItem(at: storeUrl)
            } catch {}
        }
        migrationAnalyticsContext = nil
    }

    private func syncEventsBatch(_ context: NSManagedObjectContext?, batchUserId: String?, events: [KSEventModel], _ onSyncComplete: SyncCompletedBlock? = nil) {
        var data = [] as [[String: Any?]]
        var eventIds = [] as [NSManagedObjectID]

        for event in events {
            var jsonProps = nil as Any?
            if let props = event.properties {
                jsonProps = try? JSONSerialization.jsonObject(with: props, options: JSONSerialization.ReadingOptions(rawValue: 0))
            }

            data.append([
                "type": event.eventType,
                "uuid": event.uuid,
                "timestamp": event.happenedAt,
                "data": jsonProps,
                "userId": event.userIdentifier,
            ])
            eventIds.append(event.objectID)
        }

        let path = "/v1/app-installs/\(OptimobileHelper.installId)/events"

        // This is a workaround for not being able to differentiate between visitor and user events
        // Visitor events are stamped with the installId as their userIdentifier
        // Pass nil for visitor batches so the HTTP client skips JWT resolution.
        let isVisitorBatch = (batchUserId == OptimobileHelper.installId)
        let authUserId: String? = isVisitorBatch ? nil : batchUserId

        var err : Error? = nil
        let networkBarrier = DispatchSemaphore(value: 0)

        eventsHttpClient.sendRequest(.POST, toPath: path, data: data, authUserId: authUserId, onSuccess: { _, _ in
            networkBarrier.signal()
        }) { _, error, _ in
            err = error
            print("Failed to send events \(err?.localizedDescription ?? "")")
            networkBarrier.signal()
        }

        networkBarrier.wait()

        if let err {
            guard case .authNotConfigured? = err as? NetworkError else {
                onSyncComplete?(err)
                return
            }
        }

        if let err = self.pruneEventsBatch(context, eventIds) {
            print("Failed to prune events batch: " + err.localizedDescription)
            onSyncComplete?(err)
            return
        }

        self.syncEventsImpl(context: context, onSyncComplete)
    }

    private func pruneEventsBatch(_ context: NSManagedObjectContext?, _ eventIds: [NSManagedObjectID]) -> Error? {
        var err: Error?

        context?.performAndWait {
            let request = NSBatchDeleteRequest(objectIDs: eventIds)

            do {
                try context?.execute(request)
            } catch {
                err = error
            }
        }

        return err
    }

    /// Fetch the next batch of events for a single user.
    ///
    /// Peeks at the oldest queued event to determine which `userIdentifier` to drain next,
    /// then returns up to 100 events for that user (oldest first).
    /// Events for other users stay in the queue and will be picked up on the next sync cycle.
    /// This ensures each HTTP request carries events for a single user
    private func fetchNextUserEventsBatch(_ context: NSManagedObjectContext?) -> [KSEventModel] {
        guard let context = context else {
            return []
        }

        do {
            // Step 1: Peek at the oldest event to determine which userIdentifier to batch.
            let peekRequest = NSFetchRequest<KSEventModel>(entityName: "Event")
            peekRequest.returnsObjectsAsFaults = false
            peekRequest.sortDescriptors = [NSSortDescriptor(key: "happenedAt", ascending: true)]
            peekRequest.fetchLimit = 1
            peekRequest.includesPendingChanges = false

            let oldest = try context.fetch(peekRequest)
            guard let firstEvent = oldest.first else {
                return []
            }

            // Step 2: Fetch up to 100 events with the same userIdentifier, oldest first.
            let batchRequest = NSFetchRequest<KSEventModel>(entityName: "Event")
            batchRequest.returnsObjectsAsFaults = false
            batchRequest.sortDescriptors = [NSSortDescriptor(key: "happenedAt", ascending: true)]
            batchRequest.fetchLimit = 100
            batchRequest.includesPendingChanges = false
            batchRequest.predicate = NSPredicate(format: "userIdentifier == %@", firstEvent.userIdentifier)

            return try context.fetch(batchRequest)
        } catch {
            print("Failed to fetch events batch: " + error.localizedDescription)
            return []
        }
    }

    // MARK: CoreData model definition

    private func getCoreDataModel() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()

        let eventEntity = NSEntityDescription()
        eventEntity.name = "Event"
        eventEntity.managedObjectClassName = NSStringFromClass(KSEventModel.self)

        var eventProps: [NSAttributeDescription] = []

        let eventTypeProp = NSAttributeDescription()
        eventTypeProp.name = "eventType"
        eventTypeProp.attributeType = .stringAttributeType
        eventTypeProp.isOptional = false
        eventProps.append(eventTypeProp)

        let happenedAtProp = NSAttributeDescription()
        happenedAtProp.name = "happenedAt"
        happenedAtProp.attributeType = .integer64AttributeType
        happenedAtProp.isOptional = false
        happenedAtProp.defaultValue = 0
        eventProps.append(happenedAtProp)

        let propertiesProp = NSAttributeDescription()
        propertiesProp.name = "properties"
        propertiesProp.attributeType = .binaryDataAttributeType
        propertiesProp.isOptional = true
        eventProps.append(propertiesProp)

        let uuidProp = NSAttributeDescription()
        uuidProp.name = "uuid"
        uuidProp.attributeType = .stringAttributeType
        uuidProp.isOptional = false
        eventProps.append(uuidProp)

        let userIdProp = NSAttributeDescription()
        userIdProp.name = "userIdentifier"
        userIdProp.attributeType = .stringAttributeType
        userIdProp.isOptional = true
        eventProps.append(userIdProp)

        eventEntity.properties = eventProps
        model.entities = [eventEntity]

        return model
    }
}
