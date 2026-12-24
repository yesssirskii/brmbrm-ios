import XCTest
@testable import brmbrm_ios

/// Ride type switching, the price shown before requesting, and the free-cancellation time.
@MainActor
final class NewRideModelTests: XCTestCase {
    private func car(pricePerKm: Decimal?) -> NearbyCar {
        NearbyCar(
            car: CarSummary(id: UUID(), make: "Porsche", model: "911", year: 2022, color: "Red", category: .sportsCar,
                            horsepower: 450, passengerSeats: 1, pricePerHour: 120, currency: "EUR", photoUrl: nil,
                            pricePerKm: pricePerKm),
            driver: DriverSummary(id: UUID(), displayName: "Ivan K.", avatarUrl: nil, city: "Zagreb", isVerified: true,
                                  ratingAverage: 5, ratingCount: 1, serviceRadiusKm: 25),
            distanceKm: 2, approximateLatitude: 45.81, approximateLongitude: 15.98,
            isAvailableToday: true, nextAvailableAt: nil)
    }

    func testDestinationRidesNeedAPricePerKm() {
        XCTAssertFalse(NewRideModel(car: car(pricePerKm: nil)).offersDestination)
        XCTAssertTrue(NewRideModel(car: car(pricePerKm: 2.5)).offersDestination)
    }

    func testJoyridePriceIsHourly() {
        let model = NewRideModel(car: car(pricePerKm: 2.5))
        model.duration = 90
        XCTAssertEqual(model.totalPrice, 180)
        XCTAssertEqual(model.effectiveDuration, 90)
    }

    func testDestinationRideHasNoPriceOrLengthUntilQuoted() {
        let model = NewRideModel(car: car(pricePerKm: 2.5))
        model.rideType = .destination
        XCTAssertNil(model.totalPrice)
        XCTAssertNil(model.effectiveDuration)
        XCTAssertNil(model.quoteRequest, "No destination yet")
        XCTAssertFalse(model.canSubmit)
    }

    func testSwitchingToDestinationDropsAgreedLocation() {
        let model = NewRideModel(car: car(pricePerKm: 2.5))
        model.meetingPoint = .agreedLocation
        model.rideType = .destination
        XCTAssertEqual(model.meetingPoint, .riderComesToDriver)
        XCTAssertEqual(model.meetingOptions, [.driverComesToRider, .riderComesToDriver])
    }

    func testPickMeUpQuoteNeedsAPickupPin() {
        let model = NewRideModel(car: car(pricePerKm: 2.5))
        model.rideType = .destination
        model.destination = PickedLocation(latitude: 45.79, longitude: 15.71, address: "Samobor")
        XCTAssertNotNil(model.quoteRequest, "From the driver's place only a destination is needed")

        model.meetingPoint = .driverComesToRider
        XCTAssertNil(model.quoteRequest)
        model.meetingLocation = PickedLocation(latitude: 45.80, longitude: 15.97, address: nil)
        XCTAssertEqual(model.quoteRequest?.pickupLatitude, 45.80)
    }

    func testPickMeUpNeedsAPinWhenTheCarWasFoundAroundAnotherPlace() async {
        let model = NewRideModel(car: car(pricePerKm: nil), needsPickupPin: true)
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        model.selectedSlot = TimeSlot(startsAt: start, endsAt: start.addingTimeInterval(3600))
        model.meetingPoint = .driverComesToRider
        await model.requestRide()
        XCTAssertEqual(model.errorMessage, t("booking.new.error_pickup_pin"))
        XCTAssertNil(model.createdRide)
    }

    func testRefundDeadlineIsTwelveHoursBeforeTheStart() {
        let model = NewRideModel(car: car(pricePerKm: nil))
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        model.selectedSlot = TimeSlot(startsAt: start, endsAt: start.addingTimeInterval(3600))
        XCTAssertEqual(model.refundDeadline, start.addingTimeInterval(-12 * 3600))
    }
}
