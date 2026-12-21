// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import HolmeTheater

/// The real Keychain, in a namespace of each test's own, so the app's saved session is never touched.
struct KeychainStoreTests {
    private struct Value: Codable, Equatable {
        var name: String
        var count: Int
    }

    /// A store no other test or run uses, and a way to clean it up afterwards.
    private func withStore(_ body: (KeychainStore) throws -> Void) throws {
        let store = KeychainStore(service: "tech.holme.theater.tests.\(UUID().uuidString)")
        defer { try? store.delete(account: "value") }
        try body(store)
    }

    @Test func nothingIsStoredAtFirst() throws {
        try withStore { store in
            let loaded = try store.load(Value.self, account: "value")
            #expect(loaded == nil)
        }
    }

    @Test func aSavedValueLoadsBack() throws {
        try withStore { store in
            try store.save(Value(name: "first", count: 1), account: "value")
            let loaded = try store.load(Value.self, account: "value")
            #expect(loaded == Value(name: "first", count: 1))
        }
    }

    @Test func savingAgainReplacesTheValue() throws {
        try withStore { store in
            try store.save(Value(name: "first", count: 1), account: "value")
            try store.save(Value(name: "second", count: 2), account: "value")
            let loaded = try store.load(Value.self, account: "value")
            #expect(loaded == Value(name: "second", count: 2))
        }
    }

    @Test func deletingRemovesTheValue() throws {
        try withStore { store in
            try store.save(Value(name: "first", count: 1), account: "value")
            try store.delete(account: "value")
            let loaded = try store.load(Value.self, account: "value")
            #expect(loaded == nil)
        }
    }

    @Test func deletingWhatIsntThereSucceeds() throws {
        try withStore { store in
            try store.delete(account: "value")
        }
    }

    @Test func accountsAndNamespacesAreKeptApart() throws {
        try withStore { store in
            let other = KeychainStore(service: store.service + ".other")
            defer { try? other.delete(account: "value") }
            try store.save(Value(name: "mine", count: 1), account: "value")
            let inAnotherAccount = try store.load(Value.self, account: "another")
            #expect(inAnotherAccount == nil)
            let inAnotherNamespace = try other.load(Value.self, account: "value")
            #expect(inAnotherNamespace == nil)
        }
    }

    @Test func aValueOfAnotherTypeFailsToDecode() throws {
        try withStore { store in
            try store.save("just a string", account: "value")
            #expect(throws: DecodingError.self) { try store.load(Value.self, account: "value") }
        }
    }
}
