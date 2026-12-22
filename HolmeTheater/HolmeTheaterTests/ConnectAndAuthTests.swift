// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import JellyfinAPI
import Synchronization
import Testing
@testable import HolmeTheater

/// Stands in for Jellyfin servers: answers each request by its scheme, host, port and path, after a delay if one is set,
/// and fails any other as if nothing were there.
///
/// Unchecked because the loading system hands each instance between its own threads; what's shared between them is
/// behind locks.
nonisolated final class FakeServerProtocol: URLProtocol, @unchecked Sendable {
    nonisolated struct Response: Sendable {
        var status = 200
        var body = Data()
        var delay: Duration = .zero
    }

    private static let routes = Mutex<[String: Response]>([:])
    private static let requests = Mutex<[URL]>([])

    /// Answers with `routes` from now on, forgetting what was asked before.
    static func reset(_ newRoutes: [String: Response]) {
        routes.withLock { $0 = newRoutes }
        requests.withLock { $0 = [] }
    }

    /// Every URL asked for since the last ``reset(_:)``, in order.
    static var requested: [URL] { requests.withLock { $0 } }

    /// A route's key: "https://host:443/path".
    static func key(_ url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        return "\(scheme)://\(url.host() ?? ""):\(port)\(url.path())"
    }

    private let work = Mutex<Task<Void, Never>?>(nil)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.requests.withLock { $0.append(url) }
        let response = Self.routes.withLock { $0[Self.key(url)] }
        // Wrapped in a `@Sendable` closure, which is checked by `self`'s type (`Sendable`, see above); the task
        // capturing `self` directly is checked by region instead, and the compiler treats `self` as the caller's.
        let answer: @Sendable () -> Void = { self.answer(url, with: response) }
        let task = Task.detached {
            if let delay = response?.delay, delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            answer()
        }
        work.withLock { $0 = task }
    }

    /// Hands `response` to the loading system, or fails as if nothing were there.
    private func answer(_ url: URL, with response: Response?) {
        guard let response else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        guard let http = HTTPURLResponse(
            url: url, statusCode: response.status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        ) else { return }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        work.withLock { $0?.cancel() }
    }
}

/// Connecting, Quick Connect approval and signing out, against ``FakeServerProtocol``. One at a time, since they share
/// its routes.
@Suite(.serialized)
struct ConnectAndAuthTests {
    private static let identity = ClientIdentity(name: "Tests", version: "1.0", deviceName: "Test Device", deviceID: "test-device")

    private static let publicInfo = Data(#"{"Id":"server-1","ServerName":"Test Server","ProductName":"Jellyfin Server","Version":"10.11.0"}"#.utf8)

    private func makeService() -> JellyfinMediaService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServerProtocol.self]
        // A suite of its own, made here so nothing else holds it (`UserDefaults` isn't `Sendable`).
        guard let defaults = UserDefaults(suiteName: "ConnectAndAuthTests") else {
            return JellyfinMediaService(identity: Self.identity, sessionConfiguration: configuration)
        }
        return JellyfinMediaService(identity: Self.identity, defaults: defaults, sessionConfiguration: configuration)
    }

    private func infoRoute(_ root: String, delay: Duration = .zero) -> (String, FakeServerProtocol.Response) {
        ("\(root)/System/Info/Public", FakeServerProtocol.Response(body: Self.publicInfo, delay: delay))
    }

    // MARK: Connecting

    @Test func triesASecureConnectionFirst() async throws {
        FakeServerProtocol.reset(Dictionary(uniqueKeysWithValues: [
            infoRoute("https://jellyfin:8096"), infoRoute("http://jellyfin:8096")
        ]))
        let server = try await makeService().connect(to: "jellyfin:8096")
        #expect(server.url.scheme == "https")
        #expect(server.name == "Test Server")
        #expect(FakeServerProtocol.requested.first?.scheme == "https")
    }

    @Test func fallsBackToPlainHTTPWhenThereIsNoSecureServer() async throws {
        FakeServerProtocol.reset(Dictionary(uniqueKeysWithValues: [infoRoute("http://jellyfin:8096")]))
        let server = try await makeService().connect(to: "jellyfin:8096")
        #expect(server.url.absoluteString == "http://jellyfin:8096")
        #expect(FakeServerProtocol.requested.map { $0.scheme } == ["https", "http"])
    }

    @Test func usesATypedSchemeAsItIs() async throws {
        FakeServerProtocol.reset(Dictionary(uniqueKeysWithValues: [
            infoRoute("https://jellyfin:8096"), infoRoute("http://jellyfin:8096")
        ]))
        let server = try await makeService().connect(to: "http://jellyfin:8096")
        #expect(server.url.scheme == "http")
        #expect(FakeServerProtocol.requested.allSatisfy { $0.scheme == "http" })
    }

    @Test func onlyTheLatestConnectWins() async throws {
        FakeServerProtocol.reset(Dictionary(uniqueKeysWithValues: [
            infoRoute("https://slow:8096", delay: .milliseconds(500)), infoRoute("https://fast:8096")
        ]))
        let service = makeService()
        let first = Task { try await service.connect(to: "https://slow:8096") }
        try await Task.sleep(for: .milliseconds(100))
        let second = try await service.connect(to: "https://fast:8096")

        #expect(second.url.host() == "fast")
        await #expect(throws: CancellationError.self) { try await first.value }
        // The slower, older one finishing last doesn't take over: a password typed now goes to the newer server.
        #expect(await service.client?.configuration.url.host() == "fast")
    }

    @Test func saysWhyEachAddressFailed() async throws {
        FakeServerProtocol.reset([:])
        do {
            _ = try await makeService().connect(to: "nowhere:8096")
            Issue.record("Connected to a server that isn't there")
        } catch MediaServiceError.underlying(let message) {
            #expect(message.contains("https://nowhere:8096"))
            #expect(message.contains("http://nowhere:8096"))
        }
    }

    // MARK: Quick Connect

    private func signedInService() async throws -> JellyfinMediaService {
        let service = makeService()
        let server = ServerInfo(id: "server-1", name: "Test Server", url: try #require(URL(string: "https://jellyfin:8920")))
        await service.restore(UserSession(server: server, userID: "user", username: "Name", accessToken: "secret"))
        return service
    }

    private func authorize(answeredWith status: Int) async throws -> Error? {
        FakeServerProtocol.reset([
            "https://jellyfin:8920/QuickConnect/Authorize": FakeServerProtocol.Response(status: status, body: Data("true".utf8))
        ])
        do {
            try await signedInService().authorizeQuickConnect(code: "123456")
            return nil
        } catch {
            return error
        }
    }

    @Test func approvesACode() async throws {
        #expect(try await authorize(answeredWith: 200) == nil)
    }

    @Test(arguments: [400, 404])
    func saysWhenACodeIsWrong(status: Int) async throws {
        guard case MediaServiceError.underlying(let message)? = try await authorize(answeredWith: status) else {
            Issue.record("Expected a message about the code")
            return
        }
        #expect(message.contains("isn't right"))
    }

    @Test func saysWhenQuickConnectIsOff() async throws {
        guard case MediaServiceError.underlying(let message)? = try await authorize(answeredWith: 403) else {
            Issue.record("Expected a message about Quick Connect")
            return
        }
        #expect(message.contains("isn't available"))
    }

    @Test func treatsARefusedTokenAsAnExpiredSession() async throws {
        guard case MediaServiceError.sessionExpired? = try await authorize(answeredWith: 401) else {
            Issue.record("Expected the session to have expired")
            return
        }
    }

    // MARK: Signing out

    @Test func signingOutDoesNotWaitForTheServer() async throws {
        // A server that takes its time revoking the token.
        FakeServerProtocol.reset([
            "https://jellyfin:8920/Sessions/Logout": FakeServerProtocol.Response(status: 204, delay: .seconds(3))
        ])
        let service = try await signedInService()

        let start = ContinuousClock.now
        await service.signOut()
        #expect(ContinuousClock.now - start < .seconds(1))

        // Nothing local is left to sign anything in with, even though the server hasn't answered.
        await #expect(throws: MediaServiceError.self) { _ = try await service.signedIn() }
        let request = await service.authorizedRequest(for: try #require(URL(string: "https://jellyfin:8920/Items")))
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }
}
