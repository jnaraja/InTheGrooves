import GrooveCore
import SwiftUI

/// The app's look (2026-12-28, Jonathan: "modern looking that fits our theme and easy to use"): a dark club panel,
/// the yellow-orange-pink "groove" gradient of the Groove Drop title for what you act on, tier colours for results.
enum Groove {
    static let bg = Color(red: 0.06, green: 0.05, blue: 0.09)
    static let card = Color.white.opacity(0.06)
    static let line = Color.white.opacity(0.09)
    static let dim = Color.white.opacity(0.55)
    static let gradient = LinearGradient(colors: [Color(red: 1, green: 0.84, blue: 0.2), Color(red: 1, green: 0.55, blue: 0.2),
                                                  Color(red: 1, green: 0.3, blue: 0.6)],
                                         startPoint: .leading, endPoint: .trailing)
    static let ready = Color(red: 0.3, green: 0.95, blue: 0.55)
    static let warn = Color(red: 1, green: 0.62, blue: 0.2)

    static func tierColor(_ t: GrooveTier?) -> Color {
        switch t {
        case .perfectPitch: return Color(red: 0.3, green: 0.95, blue: 0.55)
        case .inThePocket: return Color(red: 0.35, green: 0.9, blue: 0.95)
        case .onBeat: return Color(red: 1, green: 0.84, blue: 0.25)
        case .offBeat: return Color(red: 1, green: 0.45, blue: 0.35)
        case nil: return dim
        }
    }
}

/// A rounded card on the dark panel.
struct GrooveCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Groove.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Groove.line, lineWidth: 1))
    }
}

/// Small spaced capitals above a group ("TRACKLIST").
struct GrooveLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.caption2.weight(.heavy)).tracking(1.4).foregroundStyle(Groove.dim)
    }
}

/// A section that folds away; its open/closed state is remembered.
struct FoldSection<Content: View>: View {
    let title: String
    let icon: String
    @Binding var open: Bool
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: icon).font(.footnote.weight(.bold)).foregroundStyle(Groove.gradient).frame(width: 18)
                    GrooveLabel(text: title)
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
                        .rotationEffect(.degrees(open ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open { content.transition(.opacity) }
        }
    }
}

/// An on/off pill: lit with the groove gradient when on.
struct ChipToggle: View {
    let title: String
    let icon: String
    @Binding var isOn: Bool
    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption.weight(.bold))
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 34)
            .foregroundStyle(isOn ? Color.black : Color.white.opacity(0.8))
            .background {
                Capsule().fill(isOn ? AnyShapeStyle(Groove.gradient) : AnyShapeStyle(Color.white.opacity(0.08)))
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? "on" : "off")
    }
}

/// A plain dark pill button with an icon.
struct PillButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 34)
                .foregroundStyle(.white)
                .background(Color.white.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Segmented choice in a capsule track, the chosen one lit.
struct GrooveSegments<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let (v, title) = options[i]
                Button { withAnimation(.easeInOut(duration: 0.15)) { selection = v } } label: {
                    Text(title).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .foregroundStyle(selection == v ? Color.black : Color.white.opacity(0.75))
                        .background {
                            if selection == v { Capsule().fill(Groove.gradient) }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.07), in: Capsule())
    }
}

/// − value + with round buttons (hole distance, green speed).
struct ValueStepper: View {
    let title: String
    let value: String
    let minus: () -> Void
    let plus: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                GrooveLabel(text: title)
                Text(value).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
            }
            Spacer()
            round("minus", minus)
            round("plus", plus)
        }
    }
    private func round(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.heavy)).frame(width: 36, height: 36)
                .foregroundStyle(.white).background(Color.white.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

/// A number with a small label (scoreboard).
struct StatTile: View {
    let title: String
    let value: String
    var sub: String? = nil
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded).weight(.heavy).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.6)
            GrooveLabel(text: title)
            if let sub { Text(sub).font(.caption2).foregroundStyle(Groove.dim) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Groove.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Groove.line, lineWidth: 1))
    }
}

/// "MEASURED" / "ESTIMATED" / "SIMULATED" tag (every number says where it comes from).
struct SourceTag: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 9, weight: .heavy)).tracking(0.8)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(Groove.dim)
            .overlay(Capsule().stroke(Groove.line, lineWidth: 1))
    }
}
