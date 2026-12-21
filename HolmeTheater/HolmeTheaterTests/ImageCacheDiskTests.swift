// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

#if canImport(UIKit)
import Foundation
import Synchronization
import Testing
import UIKit
@testable import HolmeTheater

/// Stands in for the server: answers image requests with a picture, but only once a test lets it, so a test can do
/// something (empty the cache, say) while a download is on its way.
///
/// Unchecked because the loading system hands each instance between its own threads; this one's only state of its own is
/// what `URLProtocol` keeps, and what's shared between them is behind ``state``'s lock.
nonisolated final class HeldImageProtocol: URLProtocol, @unchecked Sendable {
    private struct State {
        var held: [HeldImageProtocol] = []
        var isReleased = false
        var arrivals: [CheckedContinuation<Void, Never>] = []
    }

    private static let state = Mutex(State())

    /// What every request is answered with.
    static let picture: Data = {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }.pngData() ?? Data()
    }()

    /// Holds requests from now on, until ``release()``.
    static func reset() {
        state.withLock { $0 = State() }
    }

    /// Returns once a request has arrived and is being held.
    static func waitForRequest() async {
        await withCheckedContinuation { continuation in
            let arrived = state.withLock { state -> Bool in
                if !state.held.isEmpty { return true }
                state.arrivals.append(continuation)
                return false
            }
            if arrived { continuation.resume() }
        }
    }

    /// Answers every held request, and any later one at once.
    static func release() {
        let held = state.withLock { state -> [HeldImageProtocol] in
            state.isReleased = true
            defer { state.held = [] }
            return state.held
        }
        for request in held { request.respond() }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (isReleased, arrivals) = Self.state.withLock { state -> (Bool, [CheckedContinuation<Void, Never>]) in
            if !state.isReleased { state.held.append(self) }
            defer { state.arrivals = [] }
            return (state.isReleased, state.arrivals)
        }
        for arrival in arrivals { arrival.resume() }
        if isReleased { respond() }
    }

    override func stopLoading() {}

    private func respond() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                  "Content-Type": "image/png", "Content-Length": String(Self.picture.count)
              ])
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.picture)
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// The disk side of the image cache, with the network stood in for by ``HeldImageProtocol``. One at a time, since they
/// share it.
@Suite(.serialized)
struct ImageCacheDiskTests {
    private func makeCache() -> ImageCache {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HeldImageProtocol.self]
        let directory = FileManager.default.temporaryDirectory.appending(path: "ImageCacheDiskTests-\(UUID().uuidString)")
        return ImageCache(directory: directory, configuration: configuration)
    }

    private let url = URL(string: "https://jellyfin.example.com/Items/x/Images/Primary?tag=t") ?? .exampleServer

    @Test func aDownloadedImageIsKeptOnDiskAndInMemory() async {
        HeldImageProtocol.reset()
        HeldImageProtocol.release()
        let cache = makeCache()
        #expect(await cache.image(for: url) != nil)
        #expect(cache.isOnDisk(url))
        #expect(cache.cachedImage(for: url) != nil)
    }

    @Test func aDownloadStillGoingWhenTheCacheIsEmptiedLeavesNothingOnDisk() async {
        HeldImageProtocol.reset()
        let cache = makeCache()
        let load = Task.detached { await cache.image(for: self.url) }
        await HeldImageProtocol.waitForRequest()

        // Signing out while the picture is on its way: it mustn't land in the folder that was just emptied.
        cache.removeAll()
        HeldImageProtocol.release()
        _ = await load.value

        #expect(!cache.isOnDisk(url))
        #expect(cache.cachedImage(for: url) == nil)
    }
}

/// The checks on what a server sends before it's kept.
struct ImageCacheLimitTests {
    /// Bytes arriving one at a time, as a response body does.
    private struct Bytes: AsyncSequence {
        typealias Element = UInt8
        let count: Int

        struct AsyncIterator: AsyncIteratorProtocol {
            var remaining: Int
            mutating func next() async throws -> UInt8? {
                guard remaining > 0 else { return nil }
                remaining -= 1
                return 0xFF
            }
        }

        func makeAsyncIterator() -> AsyncIterator { AsyncIterator(remaining: count) }
    }

    @Test func aBodyWithinTheLimitIsCollected() async {
        let data = await ImageCache.collect(Bytes(count: 1000), limit: 4096)
        #expect(data?.count == 1000)
    }

    @Test func aBodyExactlyAtTheLimitIsCollected() async {
        let data = await ImageCache.collect(Bytes(count: 4096), limit: 4096)
        #expect(data?.count == 4096)
    }

    @Test func aBodyPastTheLimitIsRefusedWhileItArrives() async {
        // The size a chunked response doesn't say up front.
        #expect(await ImageCache.collect(Bytes(count: 4097), limit: 4096) == nil)
    }

    private func png(width: Int, height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try #require(image.pngData())
    }

    @Test func anImageWithinTheSizeIsDecodedAsItIs() throws {
        let image = try #require(ImageCache.makeImage(from: try png(width: 450, height: 675)))
        #expect(image.size == CGSize(width: 450, height: 675))
    }

    @Test func anOversizedImageIsScaledDownAsItsRead() throws {
        let image = try #require(ImageCache.makeImage(from: try png(width: 4000, height: 1000)))
        let cgImage = try #require(image.cgImage)
        #expect(max(cgImage.width, cgImage.height) == ImageCache.maxDecodedPixelSize)
        // In proportion.
        #expect(cgImage.height == ImageCache.maxDecodedPixelSize / 4)
    }

    @Test func somethingThatIsntAnImageIsNil() {
        #expect(ImageCache.makeImage(from: Data("<html>".utf8)) == nil)
    }
}
#endif
