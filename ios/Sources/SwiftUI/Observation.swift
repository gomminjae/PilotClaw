#if os(WASI)
import Observation
import PilotClawRuntime
import SwiftOpenUI

extension EnvironmentObservableModifierView: PreviewEnvironmentModifier {
    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        var environment = environment
        environment.setObject(object)
        return environment
    }
}

final class PreviewObservation: Observable, Sendable {
    private let registrar = ObservationRegistrar()

    // Include a lifetime dependency in the one-shot tracking so ending the pass
    // removes all of its registrations, even on models that are never mutated.
    private var lifetime: Void { registrar.access(self, keyPath: \.lifetime) }

    deinit { registrar.didSet(self, keyPath: \.lifetime) }

    func track<Value>(_ render: () throws -> Value) throws -> Value {
        let result = withObservationTracking(options: .didSet) {
            _ = lifetime
            return Result(catching: render)
        } onChange: { [weak self] event in
            guard !event.matches(\PreviewObservation.lifetime) else { return }
            // The current event or a Swift task may publish before the host runs this job.
            schedulePreviewRefresh { [weak self] in self != nil }
        }
        return try result.get()
    }
}
#endif
