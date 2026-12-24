import XCTest
@testable import brmbrm_ios

/// Answers the app's requests without a server. Set `handler` in each test.
final class StubServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (URLRequest) throws -> (Int, String) = { _ in throw URLError(.notConnectedToInternet) }
    nonisolated(unsafe) static var bodies: [String] = []

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
            Self.bodies.append(String(decoding: data, as: UTF8.self))
        }
        do {
            let (status, body) = try Self.handler(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

/// The problems found in the App Store review: stale prices, payments shown as failed, lost logins and so on.
@MainActor
final class AppStoreReadinessTests: XCTestCase {
    private var tokens: TokenStore!
    private var api: APIClient!
    private var language: AppLanguage!

    override func setUp() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        tokens = TokenStore(service: "org.example.brmbrm-tests")
        api = APIClient(baseURL: URL(string: "http://stub.test")!, tokens: tokens, session: URLSession(configuration: configuration))
        StubServer.bodies = []
        language = Localizer.shared.language
        Localizer.shared.language = .en
    }

    override func tearDown() async throws {
        tokens.clear()
        Localizer.shared.language = language
    }

    // MARK: Price and times

    private func bookingModel() -> NewRideModel {
        let car = NearbyCar(
            car: CarSummary(id: UUID(), make: "Porsche", model: "911", year: 2022, color: "Red", category: .sportsCar,
                            horsepower: 450, passengerSeats: 1, pricePerHour: 100, currency: "EUR", photoUrl: nil, pricePerKm: 2),
            driver: DriverSummary(id: UUID(), displayName: "Ivan K.", avatarUrl: nil, city: "Zagreb", isVerified: true,
                                  ratingAverage: 5, ratingCount: 1, serviceRadiusKm: 25),
            distanceKm: 2, approximateLatitude: 45.81, approximateLongitude: 15.98, isAvailableToday: true, nextAvailableAt: nil)
        return NewRideModel(car: car, cars: CarsService(api: api), drivers: DriversService(api: api), rides: RidesService(api: api))
    }

    /// 60 min for 100 €, any other length for 1000 €, always with one start time.
    private func answerSlots(price: Int = 100) {
        StubServer.handler = { request in
            guard request.url!.path.hasSuffix("/slots") else { return (409, #"{"title":"The price changed.","code":"price_changed"}"#) }
            let minutes = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "durationMinutes" }!.value!
            let end = minutes == "60" ? "2033-05-18T04:33:20Z" : "2033-05-18T05:33:20Z"
            return (200, """
            {"carId":"\(UUID())","date":"2033-05-18","timeZoneId":"Europe/Zagreb","durationMinutes":\(minutes),"currency":"EUR",
             "price":\(minutes == "60" ? price : 1000),"slots":[{"startsAt":"2033-05-18T03:33:20Z","endsAt":"\(end)"}]}
            """)
        }
    }

    func testChangingTheLengthDropsTheOldPriceAndTimeAtOnce() async {
        let model = bookingModel()
        answerSlots()
        await model.loadSlots()
        model.selectedSlot = model.slots.first
        XCTAssertTrue(model.canSubmit)

        model.duration = 120
        XCTAssertNil(model.selectedSlot)
        XCTAssertEqual(model.slots, [])
        XCTAssertEqual(model.slotsState, .loading)
        XCTAssertEqual(model.totalPrice, 200, "The estimate for two hours, not the old price for one")
        XCTAssertFalse(model.canSubmit)

        await model.loadSlots()
        XCTAssertEqual(model.totalPrice, 1000)
    }

    func testNothingCanBeBookedWhenLoadingTheTimesFailed() async {
        let model = bookingModel()
        answerSlots()
        await model.loadSlots()
        let slot = model.slots.first
        StubServer.handler = { _ in (500, "") }
        await model.loadSlots()
        model.selectedSlot = slot
        XCTAssertFalse(model.canSubmit)
    }

    func testTheShownPriceIsSentAndAChangedOneIsShownInstead() async {
        let model = bookingModel()
        answerSlots()
        await model.loadSlots()
        model.selectedSlot = model.slots.first
        answerSlots(price: 130)
        await model.requestRide()
        XCTAssertTrue(StubServer.bodies.contains { $0.contains(#""expectedPrice":100"#) }, "\(StubServer.bodies)")
        XCTAssertNil(model.createdRide)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.totalPrice, 130)
    }

    // MARK: Payment

    func testAPaidRideIsNeverCalledFailedWhenTheServerCannotBeReached() async {
        let id = UUID()
        StubServer.handler = { _ in throw URLError(.networkConnectionLost) }
        guard case .confirming(nil) = await RidePaymentFlow(rides: RidesService(api: api)).confirmPayment(id, attempts: 2, delay: .zero) else {
            return XCTFail("Should keep confirming")
        }
        XCTAssertTrue(RidePaymentFlow.confirming.contains(id))
    }

    func testARideBeingConfirmedCannotBePaidTwiceAndEndsUpRequested() async throws {
        let ride = Ride.sample(status: .awaitingPayment)
        StubServer.handler = { _ in (502, "") }
        _ = await RidePaymentFlow(rides: RidesService(api: api)).confirmPayment(ride.id, attempts: 1)
        let model = RideDetailModel(ride: ride, rides: RidesService(api: api))
        XCTAssertFalse(model.canPay)

        let paid = String(decoding: try JSONEncoder.api.encode(ride), as: UTF8.self).replacingOccurrences(of: "awaitingPayment", with: "requested")
        StubServer.handler = { _ in (200, paid) }
        await model.keepConfirmingPayment()
        XCTAssertEqual(model.ride.status, .requested)
        XCTAssertFalse(model.isConfirmingPayment)
    }

    func testARideBeingConfirmedIsRememberedAfterTheAppCloses() async {
        let id = UUID()
        StubServer.handler = { _ in (502, "") }
        let flow = RidePaymentFlow(rides: RidesService(api: api))
        _ = await flow.confirmPayment(id, attempts: 1)
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "ridesConfirmingPayment")?.contains(id.uuidString), true)

        let paid = String(decoding: try! JSONEncoder.api.encode(Ride.sample(status: .requested)), as: UTF8.self)
        StubServer.handler = { _ in (200, paid) }
        _ = await flow.confirmPayment(id, attempts: 1)
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "ridesConfirmingPayment")?.contains(id.uuidString), false)
    }

    func testTheChosenLanguageIsPassedOnToTheSystem() {
        let before = UserDefaults.standard.object(forKey: "AppleLanguages")
        defer { UserDefaults.standard.set(before, forKey: "AppleLanguages") }
        Localizer.shared.language = .hr
        XCTAssertEqual(Locale.preferredLanguages.first?.hasPrefix("hr"), true)
        Localizer.shared.language = .en
        XCTAssertEqual(Locale.preferredLanguages.first?.hasPrefix("en"), true)
    }

    // MARK: Login

    private func saveTokens() {
        let user = User(id: UUID(), email: "a@example.test", username: "ana", firstName: "Ana", lastName: "Kos", phoneNumber: nil,
                        avatarUrl: nil, role: .joyRider, createdAt: .now)
        tokens.save(AuthResponse(accessToken: "a", accessTokenExpiresAt: .distantFuture, refreshToken: "r", refreshTokenExpiresAt: .distantFuture, user: user))
    }

    func testAServerErrorAtLaunchKeepsTheLogin() async {
        for answer in [(500, ""), (404, "Application not found"), (200, "not json")] {
            saveTokens()
            StubServer.handler = { _ in answer }
            let session = SessionStore(api: api, tokens: tokens)
            await session.restore()
            guard case .offline = session.state else { return XCTFail("\(answer) gave \(session.state)") }
            XCTAssertNotNil(tokens.current)
        }
    }

    func testARejectedLoginAtLaunchSignsOut() async {
        saveTokens()
        StubServer.handler = { _ in (401, #"{"title":"Invalid refresh token.","code":"invalid_refresh_token"}"#) }
        let session = SessionStore(api: api, tokens: tokens)
        await session.restore()
        XCTAssertEqual(session.state, .signedOut)
        XCTAssertNil(tokens.current)
    }

    // MARK: Texts, times, phone numbers, pushes

    func testCroatianNeverShowsTheServersEnglish() {
        Localizer.shared.language = .hr
        let unknown = APIError.server(status: 409, message: "Something in English.", code: "brand_new_code", fieldErrors: [:])
        XCTAssertEqual(unknown.localizedDescription, t("errors.generic"))
        let known = APIError.server(status: 409, message: "English", code: "price_changed", fieldErrors: [:])
        XCTAssertEqual(known.localizedDescription, t("errors.server.price_changed"))
        XCTAssertNotEqual(known.localizedDescription, "errors.server.price_changed")
    }

    func testRideTimesAreShownInTheDriversZone() {
        var ride = Ride.sample(status: .confirmed)
        ride.timeZoneId = "Asia/Tokyo"
        let noonInTokyo = ISO8601DateFormatter().date(from: "2027-01-10T03:00:00Z")!
        XCTAssertEqual(ride.time(noonInTokyo), "12:00")
        XCTAssertEqual(ride.timeRange.contains("Tokyo"), TimeZone.current.secondsFromGMT(for: ride.startsAt) != 9 * 3600)
        ride.timeZoneId = nil
        XCTAssertFalse(ride.timeRange.contains("("))
    }

    func testPhoneNumbers() {
        for good in ["+385 91 234 5678", "091/234-5678", "(01) 234 567"] { XCTAssertTrue(PhoneNumber.isValid(good), good) }
        for bad in ["12345", "call me", "+385+91234567", "1234567890123456"] { XCTAssertFalse(PhoneNumber.isValid(bad), bad) }
        XCTAssertNil(PhoneNumber.normalize("  "))
    }

    func testASecondTapOnTheSameRideCountsAgain() {
        let router = PushRouter()
        let push = ["rideId": UUID().uuidString]
        router.opened(push)
        router.opened(push)
        XCTAssertEqual(router.tapCount, 2)
        router.opened(["type": "payoutSetupNeeded"])
        XCTAssertEqual(router.tapCount, 2)
    }
}
