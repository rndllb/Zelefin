import XCTest
@testable import Zelefin

final class QuickConnectTests: XCTestCase {
    func testGroupsSixCharacterCode() {
        let handshake = QuickConnectHandshake(code: "148293", secret: "secret")
        XCTAssertEqual(handshake.groupedCode, "148  293")
    }

    func testLeavesOtherCodesUngrouped() {
        let handshake = QuickConnectHandshake(code: "12", secret: "secret")
        XCTAssertEqual(handshake.groupedCode, "12")
    }

    func testReadsEnabledFlagFromJSONBoolean() {
        XCTAssertEqual(QuickConnectClient.enabledFlag(from: Data("true".utf8)), true)
        XCTAssertEqual(QuickConnectClient.enabledFlag(from: Data("false".utf8)), false)
    }

    func testQuickConnectDisabledCopy() {
        XCTAssertEqual(
            ZelefinError.quickConnectDisabled.errorDescription,
            "Quick Connect is turned off on this server."
        )
    }

    func testEmbyQuickConnectReadsNumericCode() throws {
        let data = Data(#"{"Code":482913,"Secret":"abc","Authenticated":false}"#.utf8)
        let handshake = try EmbyQuickConnect.handshake(from: data)
        XCTAssertEqual(handshake.code, "482913")
        XCTAssertEqual(handshake.groupedCode, "482  913")
        XCTAssertNil(EmbyQuickConnect.authorizedSecret(from: data, fallback: "abc"))
    }

    func testEmbyQuickConnectAuthorizedSecret() {
        let data = Data(#"{"Secret":"approved","Authenticated":true}"#.utf8)
        XCTAssertEqual(EmbyQuickConnect.authorizedSecret(from: data, fallback: "pending"), "approved")
    }
}
