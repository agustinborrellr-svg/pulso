import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PulseIntegrations

/// A token refresh that answers slowly; everything else answers at once.
private final class SlowRefreshTransport: HTTPTransport, @unchecked Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        if request.url?.path == "/oauth/token" {
            try await Task.sleep(nanoseconds: 300_000_000)
            return (Data(#"{"access_token":"new","refresh_token":"r2","expires_at":4102444800}"#.utf8), 200)
        }
        return (Data(), 200)
    }
}

private final class TokenLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String?] = []
    func add(_ t: StravaTokens?) { lock.lock(); values.append(t?.accessToken); lock.unlock() }
    var all: [String?] { lock.lock(); defer { lock.unlock() }; return values }
}

final class StravaConcurrencyTests: XCTestCase {
    func testDisconnectDuringARefreshIsNotUndoneByIt() async throws {
        let client = StravaClient(credentials: StravaCredentials(clientID: "id", clientSecret: "s"),
                                  tokens: StravaTokens(accessToken: "old", refreshToken: "r", expiresAt: 0),
                                  transport: SlowRefreshTransport())
        let log = TokenLog()
        client.onTokens = { log.add($0) }
        let refresh = Task { try await client.accessToken() } // expired: refreshes (slowly)
        try await Task.sleep(nanoseconds: 50_000_000)
        await client.disconnect()
        do {
            _ = try await refresh.value
            XCTFail("a refresh that outlived the disconnect must not hand out a token")
        } catch StravaError.notConnected {}
        XCTAssertNil(client.tokens, "still disconnected")
        XCTAssertFalse(client.isConnected)
        XCTAssertEqual(log.all, [nil], "the Keychain was told nil once and never got the refreshed tokens")
    }

    func testARefreshWithoutDisconnectStoresTheNewTokens() async throws {
        let client = StravaClient(credentials: StravaCredentials(clientID: "id", clientSecret: "s"),
                                  tokens: StravaTokens(accessToken: "old", refreshToken: "r", expiresAt: 0),
                                  transport: SlowRefreshTransport())
        let token = try await client.accessToken()
        XCTAssertEqual(token, "new")
        XCTAssertEqual(client.tokens?.refreshToken, "r2")
    }
}
