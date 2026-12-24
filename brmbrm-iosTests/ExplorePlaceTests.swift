import XCTest
@testable import brmbrm_ios

/// The place a rider chose in Explore: remembered between launches.
@MainActor
final class ExplorePlaceTests: XCTestCase {
    private let split = SearchPlace(latitude: 43.5081, longitude: 16.4402, name: "Split")

    override func setUp() async throws { SearchPlace.saved = nil }
    override func tearDown() async throws { SearchPlace.saved = nil }

    func testStartsAroundThePhone() {
        let model = ExploreModel()
        XCTAssertNil(model.place)
        XCTAssertNil(model.pickerStart)
    }

    func testRemembersTheChosenPlace() {
        SearchPlace.saved = split
        let model = ExploreModel()
        XCTAssertEqual(model.place, split)
        XCTAssertEqual(model.locationLabel, "Split, 30 km")
        XCTAssertEqual(model.pickerStart?.latitude, split.latitude)
    }

    func testCanBeCleared() {
        SearchPlace.saved = split
        SearchPlace.saved = nil
        XCTAssertNil(SearchPlace.saved)
    }
}
