import XCTest
@testable import PushEngage

private final class StuckState {
    let callBudget = 50
    var decodeCalls = 0
    var budgetExhausted = false
}

private struct StuckError: Error {}

private struct StuckUnkeyedContainer: UnkeyedDecodingContainer {
    let state: StuckState
    var codingPath: [CodingKey] { [] }
    var count: Int? { 2 }
    var currentIndex: Int { 0 }

    var isAtEnd: Bool {
        if state.decodeCalls >= state.callBudget {
            state.budgetExhausted = true
            return true
        }
        return false
    }

    private func fail<T>() throws -> T {
        state.decodeCalls += 1
        throw StuckError()
    }

    mutating func decodeNil() throws -> Bool { false }
    mutating func decode(_ type: Bool.Type) throws -> Bool { try fail() }
    mutating func decode(_ type: String.Type) throws -> String { try fail() }
    mutating func decode(_ type: Double.Type) throws -> Double { try fail() }
    mutating func decode(_ type: Float.Type) throws -> Float { try fail() }
    mutating func decode(_ type: Int.Type) throws -> Int { try fail() }
    mutating func decode(_ type: Int8.Type) throws -> Int8 { try fail() }
    mutating func decode(_ type: Int16.Type) throws -> Int16 { try fail() }
    mutating func decode(_ type: Int32.Type) throws -> Int32 { try fail() }
    mutating func decode(_ type: Int64.Type) throws -> Int64 { try fail() }
    mutating func decode(_ type: UInt.Type) throws -> UInt { try fail() }
    mutating func decode(_ type: UInt8.Type) throws -> UInt8 { try fail() }
    mutating func decode(_ type: UInt16.Type) throws -> UInt16 { try fail() }
    mutating func decode(_ type: UInt32.Type) throws -> UInt32 { try fail() }
    mutating func decode(_ type: UInt64.Type) throws -> UInt64 { try fail() }
    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T { try fail() }
    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws
        -> KeyedDecodingContainer<NestedKey> { try fail() }
    mutating func nestedUnkeyedContainer() throws -> UnkeyedDecodingContainer { try fail() }
    mutating func superDecoder() throws -> Decoder { try fail() }
}

private struct StuckDecoder: Decoder {
    let state: StuckState
    var codingPath: [CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }
    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> { throw StuckError() }
    func unkeyedContainer() throws -> UnkeyedDecodingContainer { StuckUnkeyedContainer(state: state) }
    func singleValueContainer() throws -> SingleValueDecodingContainer { throw StuckError() }
}

final class IAMCampaignListSkipGuardTests: XCTestCase {

    func test_entryThatCannotEvenBeSkipped_endsTheLoop() throws {
        let state = StuckState()

        let list = try IAMCampaignList(from: StuckDecoder(state: state))

        XCTAssertFalse(state.budgetExhausted, "the loop kept retrying an entry it could not move past")
        XCTAssertLessThan(state.decodeCalls, 10)
        XCTAssertTrue(list.campaigns.isEmpty)
    }
}
