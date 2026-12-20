import SwiftUI

extension View {
    /// The style of text that explains a setting, in every Settings tab and
    /// sheet: callout size (12 pt) in the secondary color. The 10 pt caption
    /// it replaces was hard to read next to the 13 pt forms (settings sidebar
    /// badges design 2026-12-20). Data shown in small type (list subtitles,
    /// counts, import status) and the dropdown keep their caption size.
    func settingsExplanation() -> some View {
        font(.callout).foregroundStyle(.secondary)
    }
}
