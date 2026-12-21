// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import HolmeTheater

/// Damaged and unusual text subtitle files, which should show whatever lines they can rather than nothing.
struct SubtitleTimestampTests {
    @Test(arguments: [
        ("01:02:03.456", 3723.456),
        ("02:03.456", 123.456),
        ("00:00:01,500", 1.5),
        (" 00:01.000 ", 1.0)
    ])
    func readsTheFormsFilesUse(timestamp: String, seconds: Double) throws {
        let value = try #require(SubtitleTimestamp.seconds(from: timestamp))
        #expect(abs(value - seconds) < 0.0001)
    }

    @Test(arguments: ["", "12", "1:2:3:4", "aa:bb", "00:xx.000"])
    func refusesAnythingElse(timestamp: String) {
        #expect(SubtitleTimestamp.seconds(from: timestamp) == nil)
    }
}

struct WebVTTEdgeCaseTests {
    @Test func readsAFileWithAByteOrderMarkAndWindowsLineEndings() {
        let cues = WebVTT.parse("\u{FEFF}WEBVTT\r\n\r\n00:00:01.000 --> 00:00:02.000\r\nHello\r\n")
        #expect(cues.map(\.text) == ["Hello"])
    }

    @Test func readsOldMacLineEndings() {
        let cues = WebVTT.parse("WEBVTT\r\r00:01.000 --> 00:02.000\rHello")
        #expect(cues.map(\.text) == ["Hello"])
    }

    @Test func keepsACueIdentifierOutOfTheText() {
        let cues = WebVTT.parse("WEBVTT\n\nintro-1\n00:01.000 --> 00:02.000\nHello")
        #expect(cues.map(\.text) == ["Hello"])
    }

    @Test func skipsABlockWithABrokenTimingLineButKeepsTheRest() {
        let cues = WebVTT.parse("WEBVTT\n\n00:01.000 --> nonsense\nLost\n\n00:03.000 --> 00:04.000\nKept")
        #expect(cues.map(\.text) == ["Kept"])
    }

    @Test func skipsACueThatIsEmptyOnceItsMarkupIsGone() {
        let cues = WebVTT.parse("WEBVTT\n\n00:01.000 --> 00:02.000\n<i></i>\n\n00:03.000 --> 00:04.000\nKept")
        #expect(cues.map(\.text) == ["Kept"])
    }

    @Test func keepsTheLinesOfAMultiLineCue() {
        let cues = WebVTT.parse("WEBVTT\n\n00:01.000 --> 00:02.000\nFirst line\nSecond line")
        #expect(cues.first?.text == "First line\nSecond line")
    }

    @Test func decodesAnEscapedEntityOnlyOnce() {
        #expect(WebVTT.plainText(of: "&amp;lt;") == "&lt;")
    }

    @Test func aFileWithNoCuesHasNone() {
        #expect(WebVTT.parse("WEBVTT\n\nNOTE nothing here").isEmpty)
        #expect(WebVTT.parse("").isEmpty)
        #expect(WebVTT.parse("not a subtitle file at all").isEmpty)
    }
}

struct SubStationAlphaEdgeCaseTests {
    private func script(_ events: String, header: String = "[Script Info]\nPlayResX: 1920\nPlayResY: 1080") -> String {
        """
        \(header)
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        \(events)
        """
    }

    @Test func readsAFileWithAByteOrderMarkAndWindowsLineEndings() {
        let source = "\u{FEFF}" + script("Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,Hello").replacingOccurrences(of: "\n", with: "\r\n")
        #expect(SubStationAlpha.parse(source).map(\.text) == ["Hello"])
    }

    @Test func keepsCommasInTheText() {
        let cues = SubStationAlpha.parse(script("Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,Well, well, well"))
        #expect(cues.first?.text == "Well, well, well")
    }

    @Test func skipsLinesWithBrokenOrBackwardsTiming() {
        let cues = SubStationAlpha.parse(script("""
        Dialogue: 0,nonsense,0:00:02.00,Default,,0,0,0,,Broken
        Dialogue: 0,0:00:05.00,0:00:04.00,Default,,0,0,0,,Backwards
        Dialogue: 0,0:00:06.00,0:00:07.00,Default,,0,0,0,,Kept
        """))
        #expect(cues.map(\.text) == ["Kept"])
    }

    @Test func skipsDrawnShapes() {
        let cues = SubStationAlpha.parse(script("""
        Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\p1}m 0 0 l 100 0 100 100 0 100{\\p0}
        Dialogue: 0,0:00:03.00,0:00:04.00,Default,,0,0,0,,Words
        """))
        #expect(cues.map(\.text) == ["Words"])
    }

    @Test func readsDialogueWithoutAScriptInfoSection() {
        let cues = SubStationAlpha.parse(script("Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,Hello", header: ""))
        #expect(cues.map(\.text) == ["Hello"])
    }

    @Test func aFileWithNoEventsHasNoCues() {
        #expect(SubStationAlpha.parse("[Script Info]\nTitle: Empty").isEmpty)
        #expect(SubStationAlpha.parse("").isEmpty)
    }
}
