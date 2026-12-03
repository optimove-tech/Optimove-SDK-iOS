//  Copyright © 2019 Optimove. All rights reserved.

import Foundation
import OptimoveCore

final class ServiceLocator {
    // MARK: - Singletons

    /// Keeps as singleton in reason to share a session state between a service consumers.
    private let _storage: StorageFacade

    /// Keeps as singleton in reason to share a session state between a service consumers.
    private lazy var _statisticService: StatisticService = StatisticServiceImpl()

    /// Keeps as singleton in reason to share a session state between a service consumers.
    private lazy var _pipelineSinglton: PipelineMutator = PipelineImpl(
        pipe: InMemoryBuffer()
    )

    /// Keeps as singleton in reason to share a session state between a service consumers.
    private lazy var _locationManager: LocationService = LocationServiceImpl()

    private lazy var _deviceStateObserver: DeviceStateObserver = DeviceStateObserverFactory(
        statisticService: statisticService(),
        synchronizer: pipeline(),
        dateTimeProvider: dateTimeProvider(),
        coreEventFactory: coreEventFactory(),
        storage: storage()
    ).build()

    /// Auth manager for JWT-based federated authentication (nil if auth not configured).
    var authManager: AuthManager?

    // MARK: - Initializer

    init(storageFacade: StorageFacade) {
        _storage = storageFacade
    }

    // MARK: - Functions

    func storage() -> OptimoveStorage {
        return _storage
    }

    func networking() -> NetworkClient {
        return NetworkClientImpl(configuration: .default)
    }

    func dateTimeProvider() -> DateTimeProvider {
        return DateTimeProviderImpl()
    }

    func statisticService() -> StatisticService {
        return _statisticService
    }

    func networkClient() -> NetworkClient {
        return NetworkClientImpl()
    }

    func configurationRepository() -> ConfigurationRepository {
        return ConfigurationRepositoryImpl(storage: storage())
    }

    func pipeline() -> Pipeline {
        return _pipelineSinglton
    }

    func configurationFetcher() -> ConfigurationFetcher {
        return ConfigurationFetcher(
            operationFactory: operationFactory(),
            configurationRepository: configurationRepository()
        )
    }

    func initializer() -> SDKInitializer {
        return SDKInitializer(
            componentFactory: componentFactory(),
            pipeline: _pipelineSinglton,
            dependencies: [
                OptimoveStrorageSDKInitializerDependency(storage: storage()),
                MultiplexLoggerStreamSDKInitializerDependency(),
            ],
            storage: storage()
        )
    }

    func loggerInitializator() -> LoggerInitializator {
        return LoggerInitializator(storage: storage())
    }

    func newTenantInfoHandler() -> NewTenantInfoHandler {
        return NewTenantInfoHandler(storage: storage())
    }

    func newVisitorIdGenerator() -> NewVisitorIdGenerator {
        return NewVisitorIdGenerator(storage: storage())
    }

    func firstTimeVisitGenerator() -> FirstRunTimestampGenerator {
        return FirstRunTimestampGenerator(storage: storage())
    }

    func installationIdGenerator() -> InstallationIdGenerator {
        return InstallationIdGenerator(storage: storage())
    }

    func deviceStateObserver() -> DeviceStateObserver {
        return _deviceStateObserver
    }
    // MARK: - Factories

    func componentFactory() -> ComponentFactory {
        return ComponentFactory(
            serviceLocator: self,
            coreEventFactory: coreEventFactory(),
            authManager: authManager
        )
    }

    func coreEventFactory() -> CoreEventFactory {
        return CoreEventFactoryImpl(
            storage: storage(),
            dateTimeProvider: dateTimeProvider(),
            locationService: _locationManager
        )
    }

    /// URLSession will not store a response whose body (the bytes received, not the
    /// decoded model) is larger than roughly 5% of the cache's disk capacity. The
    /// capacity of `URLCache.shared` depends on the OS version and on whatever the
    /// host app configured, and is commonly small enough that the tenant configuration
    /// response does not fit. When it doesn't, it is never cached, no validator is
    /// kept, no conditional request is sent, and the whole file is downloaded again
    /// on every launch. A dedicated cache with a known, larger capacity keeps the
    /// entry, letting URLSession revalidate with `If-None-Match` and serve from disk
    /// while the response is fresh.
    ///
    /// Scoped to configuration networking so nothing else changes caching behaviour,
    /// and deliberately not `URLCache.shared`, which belongs to the host app.
    ///
    /// `static`, because `networkingFactory()` returns a new instance per call and the
    /// cache has to outlive them to be of any use.
    static let configurationURLCache = URLCache(
        memoryCapacity: 2 << 20,
        diskCapacity: 20 << 20,
        diskPath: "com.optimove.configuration-cache"
    )

    func networkingFactory() -> NetworkingFactory {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = ServiceLocator.configurationURLCache
        configuration.requestCachePolicy = .useProtocolCachePolicy

        return NetworkingFactory(
            networkClient: NetworkClientImpl(configuration: configuration),
            requestBuilderFactory: NetworkRequestBuilderFactory(
                serviceLocator: self
            )
        )
    }

    func operationFactory() -> OperationFactory {
        return OperationFactory(
            configurationRepository: configurationRepository(),
            networking: networkingFactory().createRemoteConfigurationNetworking()
        )
    }
}
