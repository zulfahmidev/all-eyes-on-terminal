import SwiftUI

/// A full-width, clickable row of a Settings list; opens the item's detail page.
struct SettingsRow<Trailing: View>: View {
    var icon: String?
    let title: String
    var subtitle: String?
    let action: () -> Void
    @ViewBuilder var trailing: () -> Trailing
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon {
                    Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                trailing()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(hovering ? Color.primary.opacity(0.05) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlainNoHighlight)
        .onHover { hovering = $0 }
    }
}

extension SettingsRow where Trailing == EmptyView {
    init(icon: String? = nil, title: String, subtitle: String? = nil, action: @escaping () -> Void) {
        self.init(icon: icon, title: title, subtitle: subtitle, action: action, trailing: { EmptyView() })
    }
}

/// A page's header: text on the left and buttons on the right when both fit; in a narrow
/// panel the buttons go on their own row (small) under the text.
struct SettingsHeaderRow<Leading: View, Buttons: View>: View {
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var buttons: () -> Buttons

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                leading()
                Spacer(minLength: 8)
                buttons()
            }
            VStack(alignment: .leading, spacing: 8) {
                leading().fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) { buttons() }.controlSize(.small)
            }
        }
    }
}

/// A row of buttons at the foot of a page: regular size when it fits, small otherwise.
struct SettingsButtonRow<Buttons: View>: View {
    @ViewBuilder var buttons: () -> Buttons

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons(); Spacer(minLength: 0) }
            HStack(spacing: 6) { buttons(); Spacer(minLength: 0) }.controlSize(.small)
        }
    }
}

/// Rows grouped in a rounded box with dividers between them.
struct SettingsRowGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// "‹ Title" at the top of a detail page: back to the list. Esc goes back too, but only
/// while focus is inside the page (`onExitCommand` on the page), never from the terminal.
struct SettingsBackButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 12))
            }
            .foregroundStyle(Color.accentColor)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help("Back to the list")
    }
}

#if DEBUG
/// What the shown Settings page has open, for the driver's `settingsstate`.
@MainActor
enum SettingsDebugState {
    static var current = "detail=false form=false confirm=false"

    static func describe(detail: Bool, form: Bool, confirm: Bool) -> String {
        "detail=\(detail) form=\(form) confirm=\(confirm)"
    }
}
#endif

/// Empty-list placeholder.
struct SettingsEmptyList: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 26)).foregroundStyle(.tertiary)
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}
