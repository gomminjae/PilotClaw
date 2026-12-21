#if os(WASI)
import Synchronization

package enum PreviewPreferences {
    private static let preferences = Mutex((
        reduceMotion: false, darkAppearance: false, displayScale: 1.0, scenePhase: UInt32(2), dynamicTypeSize: UInt32(0)
    ))

    package static var reduceMotion: Bool {
        preferences.withLock { $0.reduceMotion }
    }

    package static var darkAppearance: Bool {
        preferences.withLock { $0.darkAppearance }
    }

    package static var displayScale: Double {
        preferences.withLock { $0.displayScale }
    }

    package static var scenePhase: UInt32 {
        preferences.withLock { $0.scenePhase }
    }

    package static var dynamicTypeSize: UInt32 {
        preferences.withLock { $0.dynamicTypeSize }
    }

    fileprivate static func configure(
        reduceMotion: Bool, darkAppearance: Bool, displayScale: Double, scenePhase: UInt32, dynamicTypeSize: UInt32
    ) {
        let scale = displayScale.isFinite && displayScale > 0 ? displayScale : 1
        preferences.withLock { $0 = (reduceMotion, darkAppearance, scale, scenePhase, dynamicTypeSize) }
    }
}

@c(pilotclaw_app_set_preferences)
public func configureAppPreferences(
    _ reduceMotion: UInt32, _ darkAppearance: UInt32, _ displayScale: Double, _ scenePhase: UInt32, _ dynamicTypeSize: UInt32
) -> Int32 {
    PreviewPreferences.configure(reduceMotion: reduceMotion != 0, darkAppearance: darkAppearance != 0,
                                 displayScale: displayScale, scenePhase: scenePhase, dynamicTypeSize: dynamicTypeSize)
    return 0
}
#endif
