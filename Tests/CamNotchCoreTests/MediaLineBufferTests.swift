import Foundation
import Testing
@testable import CamNotchCore

/// Feeds each chunk and drains it, as `MediaProvider.receive` does.
private func frames(_ chunks: [String], into buffer: inout MediaLineBuffer) -> [String] {
    var out: [String] = []
    for chunk in chunks {
        buffer.append(Data(chunk.utf8))
        while let line = buffer.next() { out.append(String(decoding: line, as: UTF8.self)) }
    }
    return out
}

private func frames(_ chunks: [String], limit: Int = 8) -> [String] {
    var buffer = MediaLineBuffer(limit: limit)
    return frames(chunks, into: &buffer)
}

@Test func emptyReadsYieldNothing() {
    #expect(frames([]) == [])
    #expect(frames(["", ""]) == [])
    #expect(frames(["\n"]) == [""])
}

@Test func multipleLinesInOneReadKeepOrder() {
    #expect(frames(["a\nbb\nccc\n"]) == ["a", "bb", "ccc"])
    #expect(frames(["a\nb", "c\n"]) == ["a", "bc"])
}

@Test func lineSplitAcrossReadsIsJoined() {
    #expect(frames(["ab", "", "cd", "e\nf", "g\n"]) == ["abcde", "fg"])
    #expect(frames(["abc", "\n"]) == ["abc"])
}

@Test func lineOfExactlyTheLimitIsKept() {
    #expect(frames(["12345678\n"]) == ["12345678"])
    #expect(frames(["1234", "5678", "\n"]) == ["12345678"])
    #expect(frames(["12345678", "\nx\n"]) == ["12345678", "x"])
}

@Test func defaultLimitIsSixteenMiB() {
    #expect(MediaLineBuffer.defaultLimit == 16 * 1_024 * 1_024)
    var buffer = MediaLineBuffer()
    let exact = Data(repeating: 0x41, count: MediaLineBuffer.defaultLimit)
    buffer.append(exact)
    #expect(buffer.next() == nil)
    buffer.append(Data([0x0A]) + Data(repeating: 0x41, count: MediaLineBuffer.defaultLimit + 1) + Data("\nok\n".utf8))
    #expect(buffer.next()?.count == MediaLineBuffer.defaultLimit)
    #expect(buffer.next() == Data("ok".utf8))
    #expect(buffer.next() == nil)
}

@Test func oversizedLineInOneReadIsSkipped() {
    #expect(frames(["a\n123456789\nb\n"]) == ["a", "b"])
}

/// The old framer cleared its buffer once it passed the limit and then parsed the rest of that line as a frame.
@Test func oversizedLineAcrossReadsIsSkippedThroughItsNewline() {
    #expect(frames(["12345", "6789", "{\"ok\":1}", "\n", "next\n"]) == ["next"])
    #expect(frames(["123456789", "tail", "\nnext\n"]) == ["next"])
    #expect(frames(["1234567", "89", "abc", "x\nn", "ext\n"]) == ["next"])
}

@Test func validJSONTailOfAnOversizedLineIsNotParsed() {
    let valid = #"{"type":"data","diff":false,"payload":{"title":"Tail"}}"#
    let next = #"{"type":"data","diff":false,"payload":{"title":"Next"}}"#
    var stream = MediaAdapterStream()
    var buffer = MediaLineBuffer(limit: 64)
    var titles: [String] = []
    for chunk in [String(repeating: "x", count: 60), String(repeating: "y", count: 10), valid, "\n" + next + "\n"] {
        buffer.append(Data(chunk.utf8))
        while let line = buffer.next() { if let value = stream.apply(line) { titles.append(value.title) } }
    }
    #expect(titles == ["Next"])
}

@Test func manySmallReadsOfAnOversizedLineStaySkipped() {
    let chunks = Array(repeating: "z", count: 1_000) + ["\n", "ok\n"]
    #expect(frames(chunks) == ["ok"])
}

@Test func resetForgetsPartialAndSkippedLines() {
    var buffer = MediaLineBuffer(limit: 8)
    #expect(frames(["part"], into: &buffer) == [])
    buffer.reset()
    #expect(frames(["new\n"], into: &buffer) == ["new"])
    #expect(frames(["123456789"], into: &buffer) == [])
    buffer.reset()
    #expect(frames(["after\n"], into: &buffer) == ["after"])
    #expect(buffer.limit == 8)
}

@Test func undrainedReadIsKeptAheadOfTheNext() {
    var buffer = MediaLineBuffer(limit: 8)
    buffer.append(Data("a\nb\nc".utf8))
    #expect(buffer.next() == Data("a".utf8))
    buffer.append(Data("d\n".utf8))
    #expect(buffer.next() == Data("b".utf8))
    #expect(buffer.next() == Data("cd".utf8))
    #expect(buffer.next() == nil)
}
