import AppKit
import Testing
@testable import SongClips

@Suite("Typed start time and step symbols")
struct FeedbackTests {
    @Test(arguments: [
        ("1:42", 102.0), ("1:42.5", 102.5), ("01:02:03", 3723.0), ("102", 102.0), ("102.5", 102.5),
        ("1m42s", 102.0), ("1m", 60.0), ("42s", 42.0), ("1h2m3s", 3723.0), (" 4:30 ", 270.0), ("0:00", 0.0),
    ])
    func readsTimestamps(text: String, expected: Double) {
        #expect(parseTimestamp(text) == expected)
    }

    @Test(arguments: ["", "abc", "1:", ":30", "1:75", "1:2:3:4", "-5", "1.2.3", "m", "4:3o", "1:30.5.1"])
    func rejectsOtherText(text: String) {
        #expect(parseTimestamp(text) == nil)
    }

    @Test func plainMessagesHaveNoEmoji() {
        #expect(PythonEngine.plainMessage("🍎 looking up album metadata/artwork on iTunes …")
                == "Looking up album metadata/artwork on iTunes …")
        #expect(PythonEngine.plainMessage("✂ cutting from the local audio file …") == "Cutting from the local audio file …")
        #expect(PythonEngine.plainMessage("  using iTunes (In Rainbows)") == "Using iTunes (In Rainbows)")
        #expect(PythonEngine.plainMessage("✅ /tmp/a.mp4  (30.0s, 3.6 MB)") == "/tmp/a.mp4  (30.0s, 3.6 MB)")
        #expect(PythonEngine.plainMessage("🎬") == "")
        #expect(PythonEngine.plainMessage("no artwork found") == "No artwork found")
    }

    @Test func everyStepHasARealSymbol() {
        for step in MakeStep.allCases {
            #expect(NSImage(systemSymbolName: step.symbol, accessibilityDescription: nil) != nil, "\(step)")
        }
    }
}
