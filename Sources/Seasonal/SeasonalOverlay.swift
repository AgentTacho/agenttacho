import AppKit
import SwiftUI

public extension View {
    /// The seasonal effects over the dropdown panel (spec 049 FR-003,
    /// FR-019, FR-020, plan D5). Applied once to the panel's root stack:
    /// takes the opening's decision when `isOpen` turns true, stops
    /// everything when it turns false, clears a running effect when
    /// `enabled` turns false (FR-015), and draws flakes, sleigh and
    /// fireworks in one `Canvas` that is never hit-testable. `log` receives
    /// the opening's diagnostics line (FR-024).
    func seasonalOverlay(isOpen: Bool, enabled: Bool, isDemoBuild: Bool,
                         log: @escaping (String) -> Void) -> some View {
        modifier(SeasonalOverlayModifier(isOpen: isOpen, enabled: enabled, isDemoBuild: isDemoBuild, log: log))
    }
}

/// See `View.seasonalOverlay(isOpen:enabled:isDemoBuild:log:)` (spec 049
/// plan D5).
struct SeasonalOverlayModifier: ViewModifier {
    let isOpen: Bool
    let enabled: Bool
    let isDemoBuild: Bool
    let log: (String) -> Void

    func body(content: Content) -> some View {
        let controller = SeasonalController.shared
        content
            // Catchers and the viewport report their frames in the panel's
            // coordinates, which are the overlay's (spec 049 plan D2).
            .coordinateSpace(.named(SeasonalPanel.space))
            .overlay {
                SeasonalCanvas(controller: controller)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onPreferenceChange(SnowCatcherMarksKey.self) { marks in
                MainActor.assumeIsolated { controller.scene.updateMarks(marks) }
            }
            .onChange(of: isOpen, initial: true) { _, open in
                if open {
                    controller.log = log
                    // Read once per opening; a change applies at the next
                    // one (spec 049 FR-021, research R5).
                    controller.opened(now: Date(), enabled: enabled, isDemoBuild: isDemoBuild,
                                      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
                } else {
                    controller.closed()
                }
            }
            .onChange(of: enabled) { _, on in controller.setEnabled(on) }
    }
}

/// The falling flakes over the whole panel (spec 049 FR-003), stepped and
/// drawn in the `Canvas` closure at up to 30 frames per second while
/// something moves; the timeline is paused otherwise, so nothing runs while
/// the dropdown is closed (FR-020, plan D4a). The closure changes only the
/// unobserved scene, so the dropdown is never re-rendered per frame.
struct SeasonalCanvas: View {
    let controller: SeasonalController
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let scene = controller.scene
        let dark = colorScheme == .dark
        // Observed: the canvas redraws (empty) as soon as the effect ends.
        let effect = controller.effect
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !controller.running)) { timeline in
            let date = timeline.date
            Canvas { context, size in
                guard effect != .none else { return }
                scene.advance(to: date, size: size)
                Self.drawFlakes(scene.field.flakes, in: &context, dark: dark)
                // The sleigh flies on top of the snow (US3 scenario 1).
                if let flight = scene.flight, let images = SantaArtwork.images, let t = scene.elapsed(at: date) {
                    Self.drawSleigh(flight, images: images, at: t, size: size, in: &context)
                }
                Self.drawSparks(scene.sparks(at: date), in: &context)
            }
        }
    }

    /// The sleigh's height in points (spec 049 FR-010).
    static let sleighHeight: CGFloat = 28

    /// The sleigh at `t` seconds after the opening: the current gallop frame
    /// (or the static silhouette), about 28 pt tall, mirrored for right to
    /// left, as a template image shaded with the panel's primary color at
    /// 0.85 so it stays visible on the light and the dark panel (spec 049
    /// FR-009, FR-010, US3 scenario 4).
    static func drawSleigh(_ flight: SantaFlight, images: [CGImage], at t: Double, size: CGSize,
                           in context: inout GraphicsContext) {
        let image = images.count == SantaFlight.frameCount ? images[flight.frameIndex(at: t)] : images[0]
        guard image.height > 0 else { return }
        let width = sleighHeight * CGFloat(image.width) / CGFloat(image.height)
        guard let center = flight.position(at: t, panelSize: size, spriteWidth: width) else { return }
        var resolved = context.resolve(Image(decorative: image, scale: 1).renderingMode(.template))
        resolved.shading = .color(Color.primary.opacity(0.85))
        var layer = context
        layer.translateBy(x: center.x, y: center.y)
        if flight.isMirrored {
            layer.scaleBy(x: -1, y: 1)
        }
        layer.draw(resolved, in: CGRect(x: -width / 2, y: -sleighHeight / 2, width: width, height: sleighHeight))
    }

    /// The firework colors, bright enough for the light and the dark panel
    /// (spec 049 FR-011); `FireworksShow.colorCount` entries.
    static let fireworkColors: [Color] = [
        Color(red: 0.98, green: 0.36, blue: 0.36),
        Color(red: 1.00, green: 0.75, blue: 0.20),
        Color(red: 0.35, green: 0.78, blue: 0.40),
        Color(red: 0.30, green: 0.62, blue: 1.00),
        Color(red: 0.78, green: 0.45, blue: 0.95),
    ]

    /// The sparks as small dots in their burst's color, fading out (spec 049
    /// FR-011).
    static func drawSparks(_ sparks: [Spark], in context: inout GraphicsContext) {
        for spark in sparks {
            let color = fireworkColors[spark.colorIndex % fireworkColors.count]
            context.fill(Path(ellipseIn: CGRect(x: spark.position.x - 1.25, y: spark.position.y - 1.25,
                                                width: 2.5, height: 2.5)),
                         with: .color(color.opacity(spark.opacity)))
        }
    }

    /// All flakes as one path: white in the dark panel, a light blue-gray in
    /// the light panel so they stay visible on it (spec 049 FR-003).
    static func drawFlakes(_ flakes: [Flake], in context: inout GraphicsContext, dark: Bool) {
        guard !flakes.isEmpty else { return }
        var path = Path()
        for flake in flakes {
            path.addEllipse(in: CGRect(x: flake.x - flake.radius, y: flake.y - flake.radius,
                                       width: flake.radius * 2, height: flake.radius * 2))
        }
        context.fill(path, with: .color(dark ? .white.opacity(0.9) : Color(red: 0.66, green: 0.74, blue: 0.84)))
    }
}

/// The New Year greeting row (spec 049 FR-011, FR-015, FR-022): 28 pt tall
/// while the opening shows the greeting, otherwise nothing. The app places
/// it as the first element of the dropdown's sections, so its height joins
/// the measured sections and the panel sizes itself; it is present from the
/// start of the opening and stays, empty, until close when the toggle goes
/// off, so the dropdown never resizes while open.
public struct SeasonalGreetingRow: View {
    /// The row's scroll id, for `snowViewport()` (spec 049 FR-011).
    static let scrollID = "agenttacho.seasonalGreetingRow"

    public init() {}

    public var body: some View {
        let controller = SeasonalController.shared
        if controller.showsGreetingRow {
            GreetingText(controller: controller)
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: 28)
                .id(Self.scrollID)
        }
    }
}

/// "Happy New Year <year>", hidden during the fireworks, fading in over
/// 0.6 s with its own timeline that runs only during the fade, then shown
/// (spec 049 FR-011); shown at once under Reduce Motion (FR-021).
struct GreetingText: View {
    let controller: SeasonalController

    var body: some View {
        switch controller.greetingPhase {
        case .hidden:
            label(opacity: 0)
        case .shown:
            label(opacity: 1)
        case .fading:
            let openedAt = controller.openedAt ?? Date()
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { timeline in
                label(opacity: FireworksShow.greetingOpacity(at: timeline.date.timeIntervalSince(openedAt)))
            }
        }
    }

    private func label(opacity: Double) -> some View {
        // String(_:) keeps the year free of grouping separators.
        Text("Happy New Year \(String(controller.greetingYear))")
            .font(.callout.weight(.semibold))
            .foregroundStyle(.primary)
            .opacity(opacity)
            .accessibilityHidden(opacity == 0)
    }
}
