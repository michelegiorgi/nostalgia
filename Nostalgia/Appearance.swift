import AppKit
import SwiftUI

/// The color scheme of every window: the one macOS uses, or always light or dark.
enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case light
    case dark

    var id: Self { self }

    init(stored: String?) {
        self = stored.flatMap(Appearance.init(rawValue:)) ?? .automatic
    }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Set on the application, so every window follows it, Settings and setup included. Automatic leaves it to macOS.
    /// It is set only when it changes: setting it at launch, even to nothing, may make windows resolve their colors late.
    @MainActor
    func apply() {
        let target: NSAppearance? = switch self {
        case .automatic: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        let application = NSApplication.shared
        guard application.appearance?.name != target?.name else { return }
        application.appearance = target
    }
}

/// A small window in the appearance's colors, as System Settings draws them. Automatic is light on its left half
/// and dark on its right.
struct AppearanceThumbnail: View {
    var appearance: Appearance

    var body: some View {
        ZStack {
            switch appearance {
            case .light:
                window(dark: false)
            case .dark:
                window(dark: true)
            case .automatic:
                window(dark: false)
                window(dark: true)
                    .mask(HStack(spacing: 0) {
                        Color.clear
                        Color.black
                    })
            }
        }
        .frame(width: 96, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func window(dark: Bool) -> some View {
        let background = dark ? Color(white: 0.16) : Color(white: 0.93)
        let pane = dark ? Color(white: 0.26) : Color.white
        let bar = dark ? Color(white: 0.36) : Color(white: 0.82)
        return ZStack(alignment: .topLeading) {
            background
            RoundedRectangle(cornerRadius: 4)
                .fill(pane)
                .padding(.top, 14)
                .padding(.leading, 12)
                .padding([.trailing, .bottom], -4)
            HStack(spacing: 3) {
                ForEach([Color.red, Color.yellow, Color.green], id: \.self) { color in
                    Circle().fill(color).frame(width: 5, height: 5)
                }
            }
            .padding(5)
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(Color.accentColor).frame(width: 34, height: 4)
                Capsule().fill(bar).frame(width: 46, height: 4)
                Capsule().fill(bar).frame(width: 28, height: 4)
            }
            .padding(.top, 22)
            .padding(.leading, 20)
        }
    }
}

/// The three appearances side by side, each a thumbnail over its name, as in System Settings.
struct AppearancePicker: View {
    @Binding var selection: Appearance

    var body: some View {
        HStack(spacing: 24) {
            ForEach(Appearance.allCases) { appearance in
                Button {
                    selection = appearance
                } label: {
                    VStack(spacing: 8) {
                        AppearanceThumbnail(appearance: appearance)
                            .padding(3)
                            .overlay {
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(Color.accentColor, lineWidth: 3)
                                    .opacity(selection == appearance ? 1 : 0)
                            }
                        Text(appearance.title)
                            .fontWeight(selection == appearance ? .semibold : .regular)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == appearance ? .isSelected : [])
            }
        }
    }
}
