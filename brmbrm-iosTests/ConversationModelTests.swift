import XCTest
@testable import brmbrm_ios

/// What happens to a message the server refuses because of offensive language.
@MainActor
final class ConversationModelTests: XCTestCase {
    private let rejection = APIError.server(status: 400, message: "Not allowed", code: "objectionable_content", fieldErrors: [:])

    private func model() -> ConversationModel {
        ConversationModel(otherUser: ChatParticipant(id: UUID(), displayName: "Ivan K.", avatarUrl: nil, isDriver: true))
    }

    func testRefusedMessageGoesBackIntoTheFieldWithTheReason() async {
        let model = model()
        await model.handle(rejection, sending: .init(body: "Bad words"))
        XCTAssertEqual(model.draft, "Bad words")
        XCTAssertNotNil(model.draftRejection)
        XCTAssertTrue(model.pending.isEmpty)

        model.draft = "Better words"
        XCTAssertNil(model.draftRejection, "Gone once the text is changed")
    }

    func testRefusedMessageDoesNotReplaceANewDraft() async {
        let model = model()
        model.draft = "Something new"
        await model.handle(rejection, sending: .init(body: "Bad words"))
        XCTAssertEqual(model.draft, "Something new")
        XCTAssertNil(model.draftRejection)
    }

    func testOtherFailuresLeaveTheFieldEmpty() async {
        let model = model()
        await model.handle(APIError.cannotConnect, sending: .init(body: "Hello"))
        XCTAssertEqual(model.draft, "")
        XCTAssertNil(model.draftRejection)
    }
}
