import XCTest
import OptimoveTest
import OptimoveCore
@testable import OptimoveSDK

// ab_307506
final class EmbeddedMessagingLocalTimeTests: XCTestCase {

    private func localTimeValue(secondsFromGMT: Int) throws -> String? {
        let service = EmbeddedMessagesService(storage: MockOptimoveStorage(), networkClient: MockNetworkClient())
        let config = EmbeddedMessagingConfig(region: "eu", tenantId: 456, brandId: "123")
        let request = try service.createGetEmbeddedMessagesRequest(
            customerId: "user@example.com",
            visitorId: "visitor-1",
            config: config,
            timeZone: TimeZone(secondsFromGMT: secondsFromGMT)!
        )
        return request.queryItems?.first(where: { $0.name == "LocalTime" })?.value
    }

    func test_ab_307506_getRequest_sendsLocalTimeInMinutesEastOfUtc() throws {
        XCTAssertEqual(try localTimeValue(secondsFromGMT: 3600), "60")
    }

    func test_ab_307506_getRequest_sendsNegativeLocalTimeWestOfUtc() throws {
        XCTAssertEqual(try localTimeValue(secondsFromGMT: -18000), "-300")
    }

    func test_ab_307506_getRequest_sendsZeroLocalTimeForUtc() throws {
        XCTAssertEqual(try localTimeValue(secondsFromGMT: 0), "0")
    }
}
