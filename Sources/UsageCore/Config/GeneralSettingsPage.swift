import Foundation

/// One page of the General tab's sidebar in Settings, in sidebar order
/// (spec 034 FR-001, FR-002). Refresh sits below Notifications, so the
/// first entry is no word that also reads as an action (walkthrough
/// 2026-10-22). The selected page is stored in the defaults
/// under `defaultsKey`, never in `config.json` (FR-003, research R2).
public enum GeneralSettingsPage: String, CaseIterable, Identifiable, Sendable {
    case appearance
    case weeklyWindow
    case notifications
    case refresh
    case sources
    case startup

    /// The defaults key of the selected page, next to the selected tab.
    public static let defaultsKey = "generalSettingsPage"

    /// The stored page, or the first page for nil or an unknown value (FR-003).
    public init(stored: String?) {
        self = stored.flatMap(GeneralSettingsPage.init(rawValue:)) ?? .appearance
    }

    public var id: String { rawValue }

    /// The sidebar entry's name.
    public var title: String {
        switch self {
        case .refresh: return "Refresh"
        case .appearance: return "Appearance"
        case .weeklyWindow: return "Weekly window"
        case .notifications: return "Notifications"
        case .sources: return "Sources"
        case .startup: return "Startup"
        }
    }

    /// The system symbol of the sidebar entry (spec 034 clarification 3),
    /// filled where a filled variant exists so it reads in white on the
    /// page's badge (settings sidebar badges design 2026-12-20).
    public var systemImage: String {
        switch self {
        case .refresh: return "arrow.clockwise"
        case .appearance: return "paintbrush.fill"
        case .weeklyWindow: return "calendar"
        case .notifications: return "bell.fill"
        case .sources: return "folder.fill"
        case .startup: return "power"
        }
    }

    /// The color of the entry's badge (settings sidebar badges design
    /// 2026-12-20). No page is blue: the tab bar above stays the only blue
    /// in the Settings window.
    public var badgeTint: SidebarBadgeTint {
        switch self {
        case .appearance: return .purple
        case .weeklyWindow: return .orange
        case .notifications: return .red
        case .refresh: return .green
        case .sources: return .teal
        case .startup: return .gray
        }
    }

    /// The page `step` places away in sidebar order, kept at the first and
    /// last page: the arrow keys move the selection and stop at the ends
    /// (settings sidebar badges design 2026-12-20).
    public func neighbor(_ step: Int) -> GeneralSettingsPage {
        let pages = Self.allCases
        let index = pages.firstIndex(of: self)! + step
        return pages[min(max(index, pages.startIndex), pages.endIndex - 1)]
    }
}

/// The badge colors of the General tab's sidebar, named rather than given
/// as SwiftUI colors so UsageCore stays free of SwiftUI; the app maps each
/// to a system color (settings sidebar badges design 2026-12-20).
public enum SidebarBadgeTint: String, CaseIterable, Sendable {
    case purple
    case orange
    case red
    case green
    case teal
    case gray
}
