import SwiftUI

struct LauncherMotion {
    enum Transition { case presentation, dismissal, search, page, folder, hover, press }

    let isEnabled: Bool
    let speed: Double

    init(preferences: Preferences, reduceMotion: Bool) {
        isEnabled = preferences.animations && !reduceMotion
        speed = preferences.animationSpeed
    }

    func animation(_ transition: Transition) -> Animation? {
        guard isEnabled else { return nil }
        let spring: Animation
        switch transition {
        case .presentation: spring = .smooth(duration: 0.30, extraBounce: 0.02)
        case .dismissal: spring = .smooth(duration: 0.21)
        case .search: spring = .smooth(duration: 0.18)
        case .page: spring = .smooth(duration: 0.32)
        case .folder: spring = .smooth(duration: 0.28, extraBounce: 0.04)
        case .hover: spring = .smooth(duration: 0.19)
        case .press: spring = .smooth(duration: 0.16)
        }
        return speed == 1 ? spring : spring.speed(speed)
    }
}

struct LauncherPresentationLayer: ViewModifier {
    @ObservedObject var presentation: LauncherPresentation
    var hiddenScale: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .scaleEffect(presentation.isPresented ? 1 : hiddenScale)
            .opacity(presentation.isPresented ? 1 : 0)
    }
}
