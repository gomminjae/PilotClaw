#if os(WASI)
import Foundation
import PilotClawRuntime

open class UISlider: UIControl {
    private var lower: Float = 0
    private var upper: Float = 1
    private var storedValue: Float = 0
    private var thumbImages: [UInt: UIImage] = [:]
    private var tracking: Tracking?
    private var animation: Task<Void, Never>?
    private var presentedValue: Float?
    private lazy var maximumTrackID = Preview.allocateViewID()
    private lazy var minimumTrackID = Preview.allocateViewID()
    private lazy var thumbID = Preview.allocateViewID()

    private struct Tracking {
        let grabOffset: CGFloat
        var lastX: CGFloat?
        var candidate: Float
    }

    open var minimumValue: Float {
        get { lower }
        set {
            guard newValue.isFinite, lower != newValue else { return }
            lower = newValue
            upper = max(lower, upper)
            updateRange()
        }
    }

    open var maximumValue: Float {
        get { upper }
        set {
            guard newValue.isFinite, upper != newValue else { return }
            upper = newValue
            lower = min(lower, upper)
            updateRange()
        }
    }

    open var value: Float {
        get { storedValue }
        set { updateValue(newValue, animated: false) }
    }

    open var isContinuous = true
    open var minimumTrackTintColor: UIColor?
    open var maximumTrackTintColor: UIColor?
    open var thumbTintColor: UIColor?

    open override var isEnabled: Bool {
        didSet { if !isEnabled { cancelPreviewTracking() } }
    }

    open func setValue(_ value: Float, animated: Bool) {
        updateValue(value, animated: animated)
    }

    open func setThumbImage(_ image: UIImage?, for state: State) {
        thumbImages[state.rawValue] = image
        setNeedsLayout()
    }

    open func thumbImage(for state: State) -> UIImage? { thumbImages[state.rawValue] }

    open var currentThumbImage: UIImage? {
        thumbImage(for: state)
            ?? (state.contains(.disabled) ? thumbImage(for: .disabled) : nil)
            ?? thumbImage(for: .normal)
    }

    open func trackRect(forBounds bounds: CGRect) -> CGRect {
        CGRect(x: bounds.minX, y: (bounds.height - 6) / 2, width: bounds.width, height: 6)
    }

    open func thumbRect(forBounds bounds: CGRect, trackRect rect: CGRect, value: Float) -> CGRect {
        let size = normalThumbSize
        let travel = rect.width - size.width
        let fraction = upper > lower ? (Double(value) - Double(lower)) / span : 0
        return CGRect(x: (rect.minX + travel * fraction).rounded(), y: (rect.midY - size.height / 2).rounded(),
                      width: size.width, height: size.height)
    }

    private var normalThumbSize: CGSize {
        thumbImage(for: .normal)?.size ?? CGSize(width: 37, height: 24)
    }

    private var span: Double { Double(upper) - Double(lower) }

    var previewValue: Float {
        // A representable may reapply its binding before a commit-only drag has sent its action.
        if !isContinuous, let tracking { return clamped(tracking.candidate) }
        return value
    }

    private func clamped(_ value: Float) -> Float {
        value.isNaN ? lower : min(max(value, lower), upper)
    }

    private func updateRange() {
        stopAnimation()
        storedValue = clamped(storedValue)
        setNeedsLayout()
    }

    private func updateValue(_ value: Float, animated: Bool) {
        let target = clamped(value)
        guard target != storedValue else { return }
        let start = presentedValue ?? storedValue
        stopAnimation()
        storedValue = target
        setNeedsLayout()
        guard animated, previewContentID != nil, !PreviewPreferences.reduceMotion else { return }
        presentedValue = start
        animation = Task { [weak self] in
            let clock = ContinuousClock()
            let began = clock.now
            let duration = Duration.milliseconds(250)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let self else { return }
                let progress = began.duration(to: clock.now) / duration
                if progress >= 1 || PreviewPreferences.reduceMotion {
                    self.presentedValue = nil
                    self.animation = nil
                    return
                }
                let eased = progress * progress * (3 - 2 * progress)
                self.presentedValue = Float((1 - eased) * Double(start) + eased * Double(target))
            }
        }
    }

    private func stopAnimation() {
        animation?.cancel()
        animation = nil
        presentedValue = nil
    }

    private func setUserValue(_ newValue: Float, notify: Bool) {
        let prior = value
        value = newValue
        if notify, prior != value { sendActions(for: .valueChanged) }
    }

    private func thumbCenter(on track: CGRect, at value: Float) -> CGFloat {
        thumbRect(forBounds: bounds, trackRect: track, value: value).midX
    }

    func cancelPreviewTracking() {
        guard tracking != nil else { return }
        tracking = nil
        isHighlighted = false
    }

    func handlePreviewSlider(_ event: SliderEvent) {
        guard isEnabled else { return }
        switch event.kind {
        case .set:
            if let newValue = event.position { setUserValue(Float(newValue), notify: true) }
        case .increment:
            setUserValue(Float(Double(value) + span / 100), notify: true)
        case .decrement:
            setUserValue(Float(Double(value) - span / 100), notify: true)
        case .minimum:
            setUserValue(lower, notify: true)
        case .maximum:
            setUserValue(upper, notify: true)
        case .cancel:
            cancelPreviewTracking()
        case .begin, .move, .end:
            guard let position = event.position, position.isFinite else { return }
            trackPointer(event.kind, x: bounds.minX + position * bounds.width)
        }
    }

    private func trackPointer(_ phase: SliderEvent.Kind, x: CGFloat) {
        let track = trackRect(forBounds: bounds)
        if phase == .begin {
            let thumb = thumbRect(forBounds: bounds, trackRect: track, value: presentedValue ?? value)
            let grabbedThumb = x >= thumb.minX && x <= thumb.maxX
            stopAnimation()
            tracking = Tracking(grabOffset: grabbedThumb ? x - thumb.midX : 0,
                                lastX: grabbedThumb ? x : nil, candidate: value)
            isHighlighted = true
        }
        guard var tracking else { return }
        let start = thumbCenter(on: track, at: lower)
        let end = thumbCenter(on: track, at: upper)
        if x != tracking.lastX, end > start {
            let position = min(1, max(0, (x - tracking.grabOffset - start) / (end - start)))
            tracking.candidate = Float(Double(lower) + position * span)
            tracking.lastX = x
            self.tracking = tracking
            setUserValue(tracking.candidate, notify: isContinuous)
        }
        if phase == .end, self.tracking != nil {
            cancelPreviewTracking()
            if !isContinuous {
                value = tracking.candidate
                sendActions(for: .valueChanged)
            }
        }
    }

    func previewElements(in frame: CGRect, enabled: Bool) throws -> [PositionedElement] {
        let track = trackRect(forBounds: bounds)
        let thumb = thumbRect(forBounds: bounds, trackRect: track, value: presentedValue ?? previewValue)
        let origin = CGPoint(x: frame.minX - bounds.minX, y: frame.minY - bounds.minY)
        var elements: [PositionedElement] = []

        func append(_ rect: CGRect, _ element: Element) {
            guard !rect.isEmpty else { return }
            elements.append(PositionedElement(frame: rect.offsetBy(dx: origin.x, dy: origin.y), element: element))
        }

        func colorBytes(_ color: UIColor) -> [UInt8] {
            var rgba = color.rgba
            if !enabled { rgba[3] /= 2 }
            return rgba
        }

        if !track.isEmpty {
            let filledWidth = min(track.width, max(0, thumb.midX - track.minX))
            let minimum = colorBytes(minimumTrackTintColor ?? UIColor(red: 0, green: 0.48, blue: 1, alpha: 1))
            let maximum = colorBytes(maximumTrackTintColor ?? .systemGray4)
            let portions = [
                PositionedElement(frame: CGRect(x: 0, y: 0, width: filledWidth, height: track.height),
                                  element: .fill(id: minimumTrackID, rgba: minimum)),
                PositionedElement(frame: CGRect(x: filledWidth, y: 0, width: track.width - filledWidth, height: track.height),
                                  element: .fill(id: maximumTrackID, rgba: maximum)),
            ]
            let content = Element.positioned(width: track.width, height: track.height, children: portions)
            append(track, .clip(spec: ShapeSpec(radius: track.height / 2), child: content))
        }

        if let image = currentThumbImage {
            let path = try PreviewBitmaps.resource(image.previewPath)
            let normalSize = normalThumbSize
            let width = thumb.width * image.size.width / normalSize.width
            let height = thumb.height * image.size.height / normalSize.height
            let rect = CGRect(x: thumb.midX - width / 2, y: thumb.midY - height / 2, width: width, height: height)
            append(rect, .image(id: thumbID, path: path, resizable: true, aspectRatio: nil, contentMode: nil))
        } else {
            append(thumb, .shape(id: thumbID, spec: ShapeSpec(radius: thumb.height / 2),
                                 rgba: colorBytes(thumbTintColor ?? .white), stroke: nil))
        }
        return elements
    }
}
#endif
