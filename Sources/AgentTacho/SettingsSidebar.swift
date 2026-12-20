import AppKit
import SwiftUI
import UsageCore

/// The General tab's page list (spec 034 FR-001; settings sidebar badges
/// design 2026-12-20): a white glyph on a colored badge, a 13 pt title and a
/// gray rounded highlight on the selected page.
///
/// It is not a `List`: macOS draws a list's selection in the accent color,
/// and the gray highlight keeps the tab bar above the only blue in the
/// window. Its rows are buttons, so a click selects and focuses the list;
/// with the list focused, the up and down arrows move the selection and stop
/// at the ends. The focus ring is off, so focus shows as a stronger gray on the
/// selected row, as a sidebar list shows it with a stronger selection color.
struct SettingsSidebar: View {
    @Binding var selection: GeneralSettingsPage
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(GeneralSettingsPage.allCases) { page in
                    row(page)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pages")
    }

    private func row(_ page: GeneralSettingsPage) -> some View {
        Button { selection = page } label: {
            HStack(spacing: 8) {
                SidebarBadge(page: page)
                Text(page.title)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
            .background {
                if selection == page {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(focused ? Color(nsColor: .tertiaryLabelColor)
                                      : Color(nsColor: .unemphasizedSelectedContentBackgroundColor))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == page ? .isSelected : [])
    }

    private func move(_ step: Int) -> KeyPress.Result {
        selection = selection.neighbor(step)
        return .handled
    }
}

/// A page's glyph in white on its tinted rounded square, as in the macOS
/// System Settings sidebar.
private struct SidebarBadge: View {
    let page: GeneralSettingsPage

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(page.badgeTint.color)
            .frame(width: 20, height: 20)
            .overlay {
                Image(systemName: page.systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

extension SidebarBadgeTint {
    /// The system color of the tint; system colors adapt to light and dark.
    var color: Color {
        switch self {
        case .purple: return .purple
        case .orange: return .orange
        case .red: return .red
        case .green: return .green
        case .teal: return .teal
        case .gray: return Color(nsColor: .systemGray)
        }
    }
}
