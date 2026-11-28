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
        case .presentation: spring = .spring(response: 0.24, dampingFraction: 0.90)
        case .dismissal: spring = .spring(response: 0.20, dampingFraction: 0.98)
        case .search: spring = .spring(response: 0.21, dampingFraction: 1)
        case .page: spring = .interactiveSpring(response: 0.26, dampingFraction: 0.93, blendDuration: 0.04)
        case .folder: spring = .spring(response: 0.28, dampingFraction: 0.88)
        case .hover: spring = .spring(response: 0.20, dampingFraction: 0.90)
        case .press: spring = .spring(response: 0.18, dampingFraction: 0.91)
        }
        return speed == 1 ? spring : spring.speed(speed)
    }
}
