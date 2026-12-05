import SwiftUI
import AppKit

// MARK: - Time helpers (everything shown in IST)

let IST = TimeZone(identifier: "Asia/Kolkata")!
let shiftSeconds: TimeInterval = 8 * 3600

var istCalendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = IST
    return c
}()

func istFormatter(_ format: String) -> DateFormatter {
    let f = DateFormatter()
    f.timeZone = IST
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = format
    return f
}
let timeFmt = istFormatter("h:mm a")
let timeSecFmt = istFormatter("h:mm:ss a")
let dayFmt = istFormatter("EEE, d MMM")

/// Longest duration accepted from user input.
let maxInputSeconds: TimeInterval = 24 * 3600

/// "3:20", "3h 20m", "3h", "45m", "3.5", "200m" -> seconds.
/// Returns nil for anything that isn't a finite value between 0 and 24h,
/// so odd input (inf, nan, 1e300, negatives) can't crash or skew the maths.
func parseDuration(_ raw: String) -> TimeInterval? {
    guard let t = parseDurationUnchecked(raw), t.isFinite, (0...maxInputSeconds).contains(t) else { return nil }
    return t
}

/// Accepts only plain decimal numbers like "3" or "3.5" (no exponents, inf, nan or signs).
func plainNumber(_ s: String) -> Double? {
    guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return nil }
    return Double(s)
}

private func parseDurationUnchecked(_ raw: String) -> TimeInterval? {
    let s = raw.lowercased().trimmingCharacters(in: .whitespaces)
    if s.isEmpty { return nil }
    if s.contains(":") {
        let p = s.split(separator: ":").map { plainNumber($0.trimmingCharacters(in: .whitespaces)) }
        guard p.count == 2, let h = p[0], let m = p[1] else { return nil }
        return h * 3600 + m * 60
    }
    if s.contains("h") || s.contains("m") {
        var total: TimeInterval = 0
        var num = ""
        var matched = false
        for ch in s {
            if ch.isNumber || ch == "." { num.append(ch) }
            else if ch == "h", let v = plainNumber(num) { total += v * 3600; num = ""; matched = true }
            else if ch == "m", let v = plainNumber(num) { total += v * 60; num = ""; matched = true }
            else if ch == " " { continue }
            else { return nil } // unexpected character, e.g. "1e3h" or "2x"
        }
        if let v = plainNumber(num) { total += v * 60 } // "3h 20" -> 20 min
        return matched ? total : nil
    }
    if let v = plainNumber(s) { return v * 3600 } // plain number = hours
    return nil
}

/// "9:30", "09:30 am", "9:30pm", "930", "21:15" -> today's date at that IST time
func parseClock(_ raw: String, now: Date) -> Date? {
    var s = raw.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ".", with: "")
    var pm = false, am = false
    if s.hasSuffix("pm") { pm = true; s.removeLast(2) }
    else if s.hasSuffix("am") { am = true; s.removeLast(2) }
    var h = 0, m = 0
    if s.contains(":") {
        let p = s.split(separator: ":")
        guard p.count == 2, let hh = Int(p[0]), let mm = Int(p[1]) else { return nil }
        h = hh; m = mm
    } else if let n = Int(s) {
        if s.count <= 2 { h = n } else { h = n / 100; m = n % 100 }
    } else { return nil }
    if pm && h < 12 { h += 12 }
    if am && h == 12 { h = 0 }
    guard (0...23).contains(h), (0...59).contains(m) else { return nil }
    var d = istCalendar.dateComponents([.year, .month, .day], from: now)
    d.hour = h; d.minute = m; d.second = 0
    return istCalendar.date(from: d)
}

func fmtDuration(_ t: TimeInterval, seconds: Bool = false) -> String {
    guard t.isFinite, abs(t) < 1e9 else { return "--" }
    let total = Int(abs(t).rounded(.down))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return seconds ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%dh %02dm", h, m)
}

// MARK: - Model

enum InputMode: String, CaseIterable { case checkIn = "Check-in time", worked = "Worked so far" }

final class ShiftModel: ObservableObject {
    @AppStorage("mode") var modeRaw = InputMode.checkIn.rawValue
    @AppStorage("checkInText") var checkInText = ""
    @AppStorage("workedText") var workedText = ""
    @AppStorage("workedEnteredAt") var workedEnteredAt: Double = 0
    @AppStorage("leaveText") var leaveText = ""
    /// Check-in tab: when you checked out (seconds since 1970), 0 = still checked in.
    @AppStorage("checkedOutAt") var checkedOutAt: Double = 0
    /// Worked-so-far tab: whether the clock is counting (checked in) or paused (checked out).
    @AppStorage("workedRunning") var workedRunning = true

    @Published var now = Date()
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.now = Date()
        }
    }

    var mode: InputMode {
        get { InputMode(rawValue: modeRaw) ?? .checkIn }
        set { modeRaw = newValue.rawValue; objectWillChange.send() }
    }

    var leave: TimeInterval { min(parseDuration(leaveText) ?? 0, shiftSeconds) }
    var required: TimeInterval { max(shiftSeconds - leave, 0) }

    // MARK: Check-in tab

    var checkInDate: Date? { parseClock(checkInText, now: now) }

    /// When you checked out, if it belongs to the current check-in
    /// (a check-out from an earlier day is ignored).
    var checkedOutDate: Date? {
        guard checkedOutAt > 0, let start = checkInDate else { return nil }
        let d = Date(timeIntervalSince1970: checkedOutAt)
        return d >= start ? d : nil
    }

    // MARK: Shared

    /// Checked in and the clock is counting.
    var isActive: Bool {
        switch mode {
        case .checkIn: return checkInDate != nil && checkedOutDate == nil
        case .worked:  return workedRunning && parseDuration(workedText) != nil
        }
    }

    var worked: TimeInterval? {
        switch mode {
        case .checkIn:
            guard let start = checkInDate else { return nil }
            return max((checkedOutDate ?? now).timeIntervalSince(start), 0)
        case .worked:
            guard let w = parseDuration(workedText) else { return nil }
            guard workedRunning, workedEnteredAt > 0 else { return w }
            return w + max(now.timeIntervalSince1970 - workedEnteredAt, 0)
        }
    }

    var remaining: TimeInterval? { worked.map { required - $0 } }

    /// When the required time is (or was) reached. In Worked-so-far mode while
    /// paused, this is when you'd finish if you checked in again right now.
    var checkout: Date? {
        switch mode {
        case .checkIn: return checkInDate.map { $0.addingTimeInterval(required) }
        case .worked:  return remaining.map { now.addingTimeInterval($0) }
        }
    }

    var progress: Double { guard let w = worked, required > 0 else { return 0 }; return min(w / required, 1) }

    // MARK: Buttons

    func checkIn() {
        let t = Date()
        switch mode {
        case .checkIn:
            checkInText = timeFmt.string(from: t)
            checkedOutAt = 0
        case .worked:
            if parseDuration(workedText) == nil { workedText = fmtDuration(0) }
            workedEnteredAt = t.timeIntervalSince1970
            workedRunning = true
        }
        objectWillChange.send()
    }

    func checkOut() {
        let t = Date()
        switch mode {
        case .checkIn:
            checkedOutAt = t.timeIntervalSince1970
        case .worked:
            if let w = worked { workedText = fmtDuration(w) } // bank the time worked so far
            workedEnteredAt = t.timeIntervalSince1970
            workedRunning = false
        }
        objectWillChange.send()
    }
}

// MARK: - UI

struct Field: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var valid: Bool
    var body: some View {
        HStack {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 70, alignment: .leading)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .rounded))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(valid ? Color.clear : Color.red.opacity(0.6), lineWidth: 1))
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: ShiftModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                Image(systemName: "clock.badge.checkmark").foregroundStyle(.tint)
                Text("8h Shift").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("IST \(timeSecFmt.string(from: model.now))")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Quit ShiftWidget")
            }

            Picker("", selection: Binding(get: { model.mode }, set: { model.mode = $0 })) {
                ForEach(InputMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()

            if model.mode == .checkIn {
                Field(label: "Checked in", placeholder: "e.g. 9:30 am (IST)",
                      text: $model.checkInText,
                      valid: model.checkInText.isEmpty || parseClock(model.checkInText, now: model.now) != nil)
            } else {
                Field(label: "Worked", placeholder: "e.g. 3h 20m or 3:20",
                      text: Binding(get: { model.workedText },
                                    set: { model.workedText = $0; model.workedEnteredAt = Date().timeIntervalSince1970 }),
                      valid: model.workedText.isEmpty || parseDuration(model.workedText) != nil)
            }
            Field(label: "Leave", placeholder: "hours, e.g. 2 or 1h 30m",
                  text: $model.leaveText,
                  valid: model.leaveText.isEmpty || parseDuration(model.leaveText) != nil)
            checkCard

            Divider()

            if let remaining = model.remaining, let checkout = model.checkout, let worked = model.worked {
                let done = remaining <= 0
                VStack(alignment: .leading, spacing: 4) {
                    Text(done ? "Overtime" : "Remaining")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Text(fmtDuration(remaining, seconds: true))
                        .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(done ? Color.green : Color.primary)
                }
                ProgressView(value: model.progress).tint(done ? .green : .accentColor)
                HStack {
                    stat("Checkout at", timeFmt.string(from: checkout), highlight: true)
                    Spacer()
                    stat("Worked", fmtDuration(worked))
                    Spacer()
                    stat("Required", fmtDuration(model.required))
                }
                if done && model.isActive {
                    Label("You can check out now", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
                }
            } else {
                Text(model.mode == .checkIn ? "Press Check in, or type your check-in time."
                                            : "Press Check in to start counting, or type how long you've worked.")
                    .multilineTextAlignment(.center)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            Text(dayFmt.string(from: model.now) + " · times in IST")
                .font(.system(size: 10)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 300)
    }

    /// Status card with a single action button: Check in when you're out,
    /// Check out when you're in. Shown in both tabs.
    var checkCard: some View {
        let st = status
        return HStack(spacing: 10) {
            Circle().fill(st.color).frame(width: 8, height: 8)
                .shadow(color: st.color.opacity(model.isActive ? 0.8 : 0), radius: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(st.title).font(.system(size: 12, weight: .semibold))
                Text(st.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 8)
            if model.isActive {
                Button { model.checkOut() } label: {
                    Label("Check out", systemImage: "stop.fill")
                }
                .buttonStyle(PillButton(color: .red))
                .help(model.mode == .worked ? "Check out: pause and save the time worked" : "Check out now")
            } else {
                Button { model.checkIn() } label: {
                    Label("Check in", systemImage: "play.fill")
                }
                .buttonStyle(PillButton(color: .green))
                .help("Check in now")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(st.color.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(st.color.opacity(0.25), lineWidth: 1))
        .animation(.easeInOut(duration: 0.15), value: model.isActive)
    }

    var status: (title: String, detail: String, color: Color) {
        switch model.mode {
        case .checkIn:
            if let out = model.checkedOutDate {
                return ("Checked out", "at " + timeFmt.string(from: out), .orange)
            }
            if let start = model.checkInDate {
                return ("Checked in", "since " + timeFmt.string(from: start), .green)
            }
            return ("Not checked in", "Press Check in when you start", .gray)
        case .worked:
            if model.isActive {
                let since = Date(timeIntervalSince1970: model.workedEnteredAt)
                return ("Counting", "since " + timeFmt.string(from: since), .green)
            }
            if let w = model.worked { return ("Paused", fmtDuration(w) + " worked so far", .orange) }
            return ("Not started", "Press Check in to start counting", .gray)
        }
    }

    func stat(_ title: String, _ value: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.system(size: highlight ? 15 : 13, weight: highlight ? .bold : .medium,
                                     design: .rounded).monospacedDigit())
        }
    }

}

/// Solid capsule button with white text that never truncates.
struct PillButton: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(.white)
            .fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(color.opacity(configuration.isPressed ? 0.7 : 0.95)))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .contentShape(Capsule())
    }
}

// MARK: - Menu bar app

@main
struct ShiftWidgetApp: App {
    @StateObject private var model = ShiftModel()

    var body: some Scene {
        MenuBarExtra {
            ContentView(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Icon in the menu bar, plus a short remaining time once a shift is running.
struct MenuBarLabel: View {
    @ObservedObject var model: ShiftModel

    /// Menu bar icons are drawn as monochrome templates by default, so the
    /// green version is built as an NSImage with isTemplate turned off.
    static let greenIcon: NSImage = {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.systemGreen]))
        let image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Shift complete")?
            .withSymbolConfiguration(config) ?? NSImage()
        image.isTemplate = false
        return image
    }()
    var body: some View {
        if let r = model.remaining, r.isFinite, abs(r) < 1e9 {
            let total = Int(abs(r)) / 60
            let text = String(format: "%@%d:%02d", r < 0 ? "+" : "", total / 60, total % 60)
            if r <= 0 {
                // Shift done: a full-colour (non-template) icon, so macOS keeps the green.
                Label { Text(text) } icon: { Image(nsImage: Self.greenIcon) }
                    .labelStyle(.titleAndIcon)
            } else {
                Label(text, systemImage: "clock").labelStyle(.titleAndIcon)
            }
        } else {
            Image(systemName: "clock")
        }
    }
}
