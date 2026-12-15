import SwiftUI

/// The song and source saved in the library, for the clip in an editor window.
struct ClipTarget: Hashable {
    var songId: Int64
    var sourceId: Int64
    var title: String
    var artist: String
}

/// The start time as text you can edit. Return applies it; a time the app cannot read beeps.
struct StartField: View {
    var start: Double
    var onChange: (Double) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Start", text: $text)
            .labelsHidden()
            .font(.title3.bold())
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .frame(width: 84)
            .focused($isFocused)
            .help("Type a start time, for example 1:42, 1:42.5 or 102, then press Return.")
            .accessibilityLabel("Start time")
            .onAppear { text = formatTenths(start) }
            .onChange(of: start) { _, value in text = formatTenths(value) }
            .onChange(of: isFocused) { _, focused in
                if !focused { apply() }
            }
            .onSubmit { apply() }
            #if os(macOS)
            .onExitCommand {
                text = formatTenths(start)
                isFocused = false
            }
            #endif
    }

    private func apply() {
        let typed = parseTimestamp(text)
        #if os(macOS)
        if typed == nil { NSSound.beep() }
        #endif
        // Show the current start now. When the model changes it (it can clamp the time),
        // onChange(of: start) shows the new value.
        text = formatTenths(start)
        if let typed { onChange(typed) }
    }
}

/// "1:42", "1:42.5", "1:01:42", "102", "102.5", "1m42s", "1m" or "42s" -> seconds. Nil for other text.
func parseTimestamp(_ text: String) -> Double? {
    let text = text.trimmingCharacters(in: .whitespaces).lowercased()
    guard !text.isEmpty else { return nil }
    if text.contains("m") || text.contains("h") || text.hasSuffix("s") {
        guard let match = text.wholeMatch(of: /(?:(\d+)h)?(?:(\d+)m)?(?:(\d+(?:\.\d+)?)s)?/),
              match.1 != nil || match.2 != nil || match.3 != nil else { return nil }
        let hours = match.1.flatMap { Double($0) } ?? 0
        let minutes = match.2.flatMap { Double($0) } ?? 0
        let seconds = match.3.flatMap { Double($0) } ?? 0
        return hours * 3600 + minutes * 60 + seconds
    }
    let parts = text.split(separator: ":", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count) else { return nil }
    var total = 0.0
    for (index, part) in parts.enumerated() {
        let isLast = index == parts.count - 1
        guard !part.isEmpty, part.allSatisfy({ $0.isNumber || (isLast && $0 == ".") }),
              let value = Double(part), value >= 0 else { return nil }
        // Minutes and seconds after a colon must be below 60.
        if index > 0, value >= 60 { return nil }
        total = total * 60 + value
    }
    return total
}

/// 101.5 -> "1:41.5"
func formatTenths(_ seconds: Double) -> String {
    let tenths = Int((max(0, seconds) * 10).rounded())
    return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
}
