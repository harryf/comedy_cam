import SwiftUI

/// The app's design system: colours, type, sizes and the few parts every
/// screen is built from. `DESIGN.md` in the repo explains the choices.
/// Screens take colours and sizes from here and write none of their own.
enum Brand {
    // Colours, sampled from the IN YOUR FACE logo.
    static let ink = Color(hex: 0x0F0F10)
    static let panel = Color(hex: 0x1A1A1D)
    static let raised = Color(hex: 0x2A2A2D)
    static let cream = Color(hex: 0xFFF3E0)
    static let muted = Color(hex: 0xFFF3E0).opacity(0.62)
    static let faint = Color(hex: 0xFFF3E0).opacity(0.16)
    static let yellow = Color(hex: 0xFFD54F)
    static let amber = Color(hex: 0xFFB300)
    static let red = Color(hex: 0xE53935)
    static let redSoft = Color(hex: 0xFF6B66)
    static let green = Color(hex: 0x7BC67E)
    /// Behind text that sits on the live picture.
    static let glass = Color(hex: 0x0F0F10).opacity(0.72)

    // Sizes.
    static let gap: CGFloat = 8
    static let pad: CGFloat = 16
    static let tileRadius: CGFloat = 10
    static let cardRadius: CGFloat = 16
    static let buttonRadius: CGFloat = 18
    /// Smallest thing a finger has to hit.
    static let touch: CGFloat = 44

    /// Poster type at a fixed size, for the show screen read at a glance.
    static func poster(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy).width(.condensed) }
    /// Poster type that follows the phone's text size, for headings.
    static func display(_ style: Font.TextStyle) -> Font { .system(style, weight: .heavy).width(.condensed) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// What a part is saying, which picks its colour.
enum Tone {
    case plain, quiet, good, wait, bad, loud

    var color: Color {
        switch self {
        case .plain: return Brand.cream
        case .quiet: return Brand.muted
        case .good: return Brand.green
        case .wait: return Brand.amber
        case .bad: return Brand.redSoft
        case .loud: return Brand.yellow
        }
    }
}

/// The three big buttons, and the main actions after the show.
struct BigButton: View {
    enum Kind { case primary, quiet, danger }
    let title: String
    let icon: String
    var kind = Kind.primary
    var on = true
    var height: CGFloat = 56
    let action: () -> Void

    var body: some View {
        Button(action: action) { BigLabel(title: title, icon: icon, kind: kind, on: on, height: height) }
            .buttonStyle(Press())
            .disabled(!on)
    }
}

/// The face of a `BigButton`, also for a system button such as `ShareLink`.
struct BigLabel: View {
    let title: String
    let icon: String
    var kind = BigButton.Kind.primary
    var on = true
    var height: CGFloat = 56

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: height * 0.3, weight: .bold))
            Text(title).font(Brand.poster(height * 0.4)).textCase(.uppercase).kerning(0.6)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: height)
        .foregroundStyle(text)
        .background(fill, in: RoundedRectangle(cornerRadius: Brand.buttonRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Brand.buttonRadius, style: .continuous)
                .strokeBorder(Brand.faint, lineWidth: on && kind != .quiet ? 0 : 1)
        }
    }

    private var fill: Color {
        guard on else { return Brand.panel }
        switch kind {
        case .primary: return Brand.yellow
        case .quiet: return Brand.raised
        case .danger: return Brand.red
        }
    }

    private var text: Color {
        guard on else { return Brand.cream.opacity(0.28) }
        switch kind {
        case .primary: return Brand.ink
        case .quiet, .danger: return Brand.cream
        }
    }
}

/// Buttons give a little when pressed. No sound and no buzz: a buzz would
/// shake the phone and the show would think it was moved.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A round button with one sign in it.
struct RoundIcon: View {
    let icon: String
    let label: String
    var tone = Tone.plain
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tone.color)
                .frame(width: Brand.touch, height: Brand.touch)
                .background(Brand.glass, in: Circle())
                .overlay { Circle().strokeBorder(Brand.faint, lineWidth: 1) }
        }
        .buttonStyle(Press())
        .accessibilityLabel(label)
    }
}

/// A small fact: a count, a state.
struct Chip: View {
    var icon: String?
    let text: String
    var tone = Tone.plain

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).foregroundStyle(tone == .plain ? Brand.muted : tone.color) }
            Text(text).foregroundStyle(tone.color)
        }
        .font(.subheadline.weight(.semibold).monospacedDigit())
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Brand.glass, in: Capsule())
        .overlay { Capsule().strokeBorder(Brand.faint, lineWidth: 1) }
    }
}

/// What the app is doing right now: a dot and a few words.
struct StatusPill: View {
    let text: String
    var tone = Tone.plain

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(tone.color).frame(width: 9, height: 9)
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.cream)
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Brand.glass, in: Capsule())
        .overlay { Capsule().strokeBorder(tone == .loud ? Brand.yellow : Brand.faint, lineWidth: 1) }
    }
}

/// Something went wrong and needs a hand.
struct NoteBanner: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).lineLimit(2).minimumScaleFactor(0.8)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Brand.cream)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Brand.red, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A screen with nothing on it yet.
struct EmptyState: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40, weight: .semibold)).foregroundStyle(Brand.yellow)
            Text(title).font(Brand.display(.title2)).textCase(.uppercase).foregroundStyle(Brand.cream)
            Text(text).font(.subheadline).foregroundStyle(Brand.muted).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// A panel that groups what belongs together.
    func card() -> some View {
        padding(14)
            .background(Brand.panel, in: RoundedRectangle(cornerRadius: Brand.cardRadius, style: .continuous))
    }
}

extension ShowRecord {
    /// The show's name as a person says it.
    var heading: String {
        if let title, !title.isEmpty { return title }
        if let place, !place.isEmpty { return place }
        return "Show"
    }

    /// When and where, for the line under the name.
    var whenLine: String {
        let day = (showStart ?? started).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        if let title, !title.isEmpty, let place, !place.isEmpty { return "\(day) · \(place)" }
        return day
    }
}

/// A wide card on the welcome screen that leads somewhere.
struct Door: View {
    let icon: String
    let title: String
    let promise: String
    let note: String
    let noteIcon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title2.weight(.bold)).foregroundStyle(Brand.yellow)
                    .frame(width: Brand.touch)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(Brand.poster(28)).textCase(.uppercase).kerning(0.6)
                        .foregroundStyle(Brand.cream).lineLimit(1)
                    Text(promise).font(.subheadline).foregroundStyle(Brand.cream)
                        .lineLimit(2).minimumScaleFactor(0.8)
                    Label(note, systemImage: noteIcon)
                        .font(.footnote).foregroundStyle(Brand.muted).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.body.weight(.bold)).foregroundStyle(Brand.muted)
            }
            .padding(Brand.pad)
            .frame(maxWidth: .infinity)
            .background(Brand.panel, in: RoundedRectangle(cornerRadius: Brand.buttonRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Brand.buttonRadius, style: .continuous)
                    .strokeBorder(Brand.faint, lineWidth: 1)
            }
        }
        .buttonStyle(Press())
        .accessibilityLabel("\(title). \(note)")
    }
}

/// The door into a mode: what it does and how the phone stands.
struct ModeDoor: View {
    let mode: Mode
    let action: () -> Void

    private var icon: String {
        switch mode {
        case .crowd: return "person.3.fill"
        case .comedian: return "music.mic"
        }
    }

    var body: some View {
        Door(icon: icon, title: mode.title, promise: mode.promise, note: mode.place,
             noteIcon: mode.upright ? "iphone" : "iphone.landscape", action: action)
    }
}
