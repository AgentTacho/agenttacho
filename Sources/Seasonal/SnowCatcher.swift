import SwiftUI

/// The panel's coordinate space, set by `seasonalOverlay`, in which the snow
/// catchers and the viewport report their frames (spec 049 plan D2).
enum SeasonalPanel {
    static let space = "agenttacho.seasonalPanel"
}

/// The marks of the snow catchers in the view tree, keyed by their own id
/// (spec 049 FR-004, FR-005, FR-008). A catcher leaving the tree drops out of
/// this value, and with it its pile.
struct SnowCatcherMarksKey: PreferenceKey {
    static let defaultValue: [UUID: SeasonalScene.CatcherMark] = [:]

    static func reduce(value: inout [UUID: SeasonalScene.CatcherMark],
                       nextValue: () -> [UUID: SeasonalScene.CatcherMark]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct InsideSnowViewportKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True inside the sections' scroll view (spec 049 plan D2).
    var insideSnowViewport: Bool {
        get { self[InsideSnowViewportKey.self] }
        set { self[InsideSnowViewportKey.self] = newValue }
    }
}

public extension View {
    /// Marks a shape whose top edge collects snow (spec 049 FR-004). It keeps
    /// its own identity, so its pile follows it through layout changes and
    /// openings (FR-008), reports the free space above its edge (FR-005) and
    /// draws its own pile, which scrolls and clips with it. Inert when
    /// `isActive` is false.
    func snowCatcher(clearance: CGFloat, isActive: Bool = true) -> some View {
        modifier(SnowCatcherModifier(clearance: clearance, isActive: isActive))
    }

    /// Marks the sections' scroll view, whose visible frame decides which
    /// catchers inside it take snow (spec 049 FR-008, plan D2).
    func snowViewport() -> some View {
        modifier(SnowViewportModifier())
    }
}

/// See `View.snowCatcher(clearance:isActive:)` (spec 049 FR-004, FR-005,
/// FR-008, FR-019).
struct SnowCatcherModifier: ViewModifier {
    let clearance: CGFloat
    let isActive: Bool
    @State private var id = UUID()
    @Environment(\.insideSnowViewport) private var insideViewport

    func body(content: Content) -> some View {
        content
            // Stored even while inert, so a band that turns tinted without
            // moving has its frame at once (FR-008).
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SeasonalPanel.space)) } action: { frame in
                SeasonalController.shared.scene.frames[id] = frame
            }
            .overlay(alignment: .top) {
                if isActive {
                    SnowPileView(id: id, clearance: clearance)
                }
            }
            // Adds to the marks of the catchers inside it (the bar tracks in
            // a band) instead of replacing them. Inert catchers report too, so
            // the scene keeps their frames until they leave the tree.
            .transformPreference(SnowCatcherMarksKey.self) { marks in
                marks[id] = SeasonalScene.CatcherMark(clearance: clearance, insideViewport: insideViewport,
                                                      isActive: isActive)
            }
    }
}

/// See `View.snowViewport()` (spec 049 plan D2). It also scrolls the New
/// Year greeting row into view when it appears, so a dropdown left
/// scrolled down shows the greeting that counts as played (FR-011, FR-012).
struct SnowViewportModifier: ViewModifier {
    func body(content: Content) -> some View {
        let controller = SeasonalController.shared
        ScrollViewReader { proxy in
            content
                .environment(\.insideSnowViewport, true)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SeasonalPanel.space)) } action: { frame in
                    controller.scene.viewport = frame
                }
                .onChange(of: controller.showsGreetingRow) { _, shown in
                    guard shown else { return }
                    // After the row joined the layout.
                    Task { @MainActor in proxy.scrollTo(SeasonalGreetingRow.scrollID, anchor: .top) }
                }
        }
    }
}

/// One catcher's pile, drawn above its top edge at 10 frames per second
/// while snow falls (spec 049 FR-005, FR-021, plan D4a). Nothing is drawn
/// while the effect is none, so the toggle going off hides the pile while it
/// stays in memory (FR-015). Never hit-testable and hidden from
/// accessibility (FR-019).
struct SnowPileView: View {
    let id: UUID
    let clearance: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    private static let height = CGFloat(SnowPiles.cap)

    var body: some View {
        let controller = SeasonalController.shared
        Group {
            if controller.effect.hasSnow {
                let dark = colorScheme == .dark
                TimelineView(.animation(minimumInterval: 1.0 / 10, paused: !controller.running)) { timeline in
                    let date = timeline.date
                    Canvas { context, size in
                        _ = date
                        // Under Reduce Motion the even layer needs only the
                        // catcher's own width and clearance (FR-021).
                        let heights = controller.pileHeights(for: id, width: size.width, clearance: clearance)
                        Self.draw(heights, in: &context, size: size, dark: dark)
                    }
                }
                .frame(height: Self.height)
                .offset(y: -Self.height)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The pile's outline from column heights, filled white at 0.9 in the
    /// dark panel and light blue-gray with a darker top line in the light
    /// panel (spec 049 FR-005, plan D2).
    static func draw(_ heights: [Float], in context: inout GraphicsContext, size: CGSize, dark: Bool) {
        guard heights.contains(where: { $0 > 0.05 }) else { return }
        let bottom = size.height
        var fill = Path()
        fill.move(to: CGPoint(x: 0, y: bottom - CGFloat(heights[0])))
        for (index, height) in heights.enumerated() {
            fill.addLine(to: CGPoint(x: CGFloat(index) + 0.5, y: bottom - CGFloat(height)))
        }
        fill.addLine(to: CGPoint(x: CGFloat(heights.count), y: bottom - CGFloat(heights[heights.count - 1])))
        fill.addLine(to: CGPoint(x: CGFloat(heights.count), y: bottom))
        fill.addLine(to: CGPoint(x: 0, y: bottom))
        fill.closeSubpath()
        if dark {
            context.fill(fill, with: .color(.white.opacity(0.9)))
            return
        }
        context.fill(fill, with: .color(Color(red: 0.90, green: 0.93, blue: 0.97)))
        // The darker top line only where snow lies, so bare stretches of
        // the edge get no line.
        var line = Path()
        var drawing = false
        for (index, height) in heights.enumerated() {
            guard height > 0.05 else {
                drawing = false
                continue
            }
            let point = CGPoint(x: CGFloat(index) + 0.5, y: bottom - CGFloat(height))
            if drawing { line.addLine(to: point) } else { line.move(to: point) }
            drawing = true
        }
        context.stroke(line, with: .color(Color(white: 0.62)), lineWidth: 0.5)
    }
}
