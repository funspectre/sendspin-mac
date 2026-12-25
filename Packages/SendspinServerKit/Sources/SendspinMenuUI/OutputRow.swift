import AppKit
import SendspinServerKit
import SwiftUI

/// An output's icon: an SF Symbol, or a template image (Music Assistant's own mark, from the
/// app's asset catalog, or loaded from its file), drawn the same way.
public enum OutputGlyph {
    case symbol(String)
    case asset(String)
    case image(NSImage)

    @ViewBuilder var image: some View {
        switch self {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 12, weight: .medium))
        case .asset(let name):
            Image(name)
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
        case .image(let image):
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
        }
    }
}

/// A row in the menu, for a speaker, the Mac's own output or a server alike: its round icon,
/// its name, the volume slider while it plays or its status, then its check. How it shows its
/// state is `SpeakerMenu.Row`; this only draws it, and says what was clicked.
public struct OutputRow: View {
    let name: String
    let glyph: OutputGlyph
    let row: SpeakerMenu.Row
    let volume: Binding<Double>?
    let format: String?
    let statusHelp: String
    let onName: () -> Void
    let onCheck: () -> Void
    let nameLabel: String?
    let deviceMenu: AnyView?
    @State private var hovering = false

    /// - Parameters:
    ///   - volume: the slider, while it plays and its volume can be set.
    ///   - format: what it receives (e.g. "FLAC · 48 kHz · 16-bit"), shown over the name while
    ///     hovering it.
    ///   - onName: clicking the icon or name, or the status beside it: play there only.
    ///   - onCheck: clicking the check (`row.click` says what it does).
    ///   - deviceMenu: the devices this output can be changed to, behind a chevron.
    ///   - nameLabel: what clicking the name does, for VoiceOver; "Play on <name> only" by default.
    public init(name: String, glyph: OutputGlyph, row: SpeakerMenu.Row, volume: Binding<Double>? = nil,
                format: String? = nil, statusHelp: String = "", nameLabel: String? = nil, deviceMenu: AnyView? = nil,
                onName: @escaping () -> Void = {}, onCheck: @escaping () -> Void = {}) {
        self.nameLabel = nameLabel
        self.deviceMenu = deviceMenu
        self.name = name
        self.glyph = glyph
        self.row = row
        self.volume = volume
        self.format = format
        self.statusHelp = statusHelp
        self.onName = onName
        self.onCheck = onCheck
    }

    public var body: some View {
        HStack(spacing: 10) {
            // Without room between them: "MacBook Pro Speakers" just fits beside the slider.
            HStack(spacing: 0) {
                Button(action: onName) {
                    HStack(spacing: 10) {
                        OutputIcon(glyph: glyph, isBlue: row.iconIsBlue)
                        // While hovering the name, the format it receives takes its place. It's drawn
                        // over the name, so nothing moves: the row has no room for both.
                        let shownFormat = hovering ? format : nil
                        Text(name)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .opacity(shownFormat == nil ? 1 : 0)
                            .overlay(alignment: .leading) {
                                if let shownFormat {
                                    Text(shownFormat)
                                        .foregroundStyle(Color.captionText)
                                        .lineLimit(1)
                                        .fixedSize()
                                }
                            }
                            .onHover { hovering = $0 }
                            // A long name is cut off.
                            .help(name)
                        Spacer(minLength: deviceMenu == nil ? 8 : 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(nameLabel ?? "Play on \(name) only")
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                if let deviceMenu {
                    Menu { deviceMenu } label: {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                            // Easy to hit, into the room before the slider.
                            .frame(width: 24, height: 38, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .padding(.trailing, -10)
                    .help("Change the output")
                    .accessibilityLabel("Change the output, now \(name)")
                }
            }

            if let volume {
                Slider(value: volume, in: 0...100)
                    .controlSize(.small)
                    // Neutral like Apple Music's AirPlay sliders, not the accent colour.
                    .tint(.primary.opacity(0.8))
                    .frame(width: 80)
                    .accessibilityLabel("\(name) volume")
            } else if let status = row.status {
                StatusLabel(text: status, showsWarning: row.showsWarning, help: statusHelp)
                    // "Identity changed" is what asks for the click, so the status takes one too.
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onName)
            }

            if row.check != .none, row.click == nil {
                // Nothing to click: for VoiceOver, the name says it's selected.
                CheckMark(check: row.check)
                    .frame(width: 30, height: 38, alignment: .trailing)
                    .help(checkLabel)
                    .accessibilityHidden(true)
            } else if row.check != .none {
                Button(action: onCheck) {
                    CheckMark(check: row.check)
                        // The row's full height and some room before it: easy to hit.
                        .frame(width: 30, height: 38, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(checkLabel)
                .accessibilityLabel(checkLabel)
                .accessibilityAddTraits(row.check == .empty ? [] : .isSelected)
            }
        }
        .frame(height: 38)
    }

    /// It plays, and its check is no button that says so.
    private var isChosen: Bool { row.iconIsBlue || (row.check == .filled && row.click == nil) }

    private var checkLabel: String {
        switch (row.check, row.click) {
        case (.spinner, _): "Connecting to \(name); click to remove it"
        case (.empty, _): "Add \(name)"
        case (_, .remove): "Remove \(name)"
        default: "\(name) plays"
        }
    }
}

/// An output's round icon: blue while it plays where it isn't groupable
/// (`SpeakerMenu.Row.iconIsBlue`), as in the Sound menu.
struct OutputIcon: View {
    let glyph: OutputGlyph
    let isBlue: Bool

    var body: some View {
        glyph.image
            .foregroundStyle(isBlue ? Color.white : Color.primary)
            .frame(width: 26, height: 26)
            .background(isBlue ? Color.accentColor : Color.secondary.opacity(0.2), in: Circle())
    }
}

/// Why an output can't play, on the right of its row: with a warning triangle when something
/// is wrong (`SpeakerMenu.Row.showsWarning`), as the Wi-Fi menu marks a network without internet.
struct StatusLabel: View {
    let text: String
    let showsWarning: Bool
    var help = ""

    var body: some View {
        HStack(spacing: 4) {
            if showsWarning {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.warningOrange)
            }
            Text(text)
                .font(.caption)
                .foregroundStyle(Color.captionText)
                .lineLimit(1)
        }
        .fixedSize()
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(showsWarning ? "Warning: \(text)" : text)
    }
}

/// The round check, as in Apple's AirPlay picker: filled while it plays, grey while it's in the
/// group but can't play, a spinner while it connects, an empty ring when it's out of the group.
struct CheckMark: View {
    let check: SpeakerMenu.Row.Check

    var body: some View {
        ZStack {
            switch check {
            case .spinner:
                ProgressView()
                    .controlSize(.small)
            case .filled, .grey:
                Circle().fill(check == .grey ? Color.idleMark : Color.accentColor)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            case .empty, .none:
                Circle().strokeBorder(Color.secondary, lineWidth: 1.5)
            }
        }
        .frame(width: 22, height: 22)
    }
}

extension Color {
    /// A darker orange than the system's in light mode, so the warning stands out on the light
    /// menu; the system's own in dark mode.
    static let warningOrange = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 0.62, blue: 0.04, alpha: 1)
            : NSColor(srgbRed: 0.76, green: 0.37, blue: 0, alpha: 1)
    })

    /// Small secondary text: the system's secondary colour has too little contrast for it in
    /// light mode (3.95:1; it takes 4.5:1).
    public static let captionText = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? .secondaryLabelColor
            : NSColor(white: 0, alpha: 0.6)
    })

    /// The grey of a check or dot that's in but not doing anything: 3:1 or more against the menu,
    /// and against the white check on it.
    public static let idleMark = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.42)
            : NSColor(white: 0, alpha: 0.5)
    })
}
