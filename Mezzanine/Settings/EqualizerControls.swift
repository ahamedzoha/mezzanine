import SwiftUI
import AppKit
import MezzanineKit

/// The ten bands side by side: each gain over its slider, its frequency under it, and a line
/// across the sliders at 0 dB.
struct EqualizerBands: View {
    let gains: [Double]
    let setGain: (Double, Int) -> Void
    @Environment(\.isEnabled) private var isEnabled

    private static let sliderHeight: CGFloat = 132
    /// The dB marks and the units at the leading edge.
    @ScaledMetric(relativeTo: .caption) private var axisWidth: CGFloat = 24

    var body: some View {
        VStack(spacing: 6) {
            row(axis: Text("dB")) { band in
                number(MusicSoundWords.gain(gains[band]))
                    .foregroundStyle(isEnabled ? .primary : .tertiary)
            }
            HStack(spacing: 0) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("+12")
                    Spacer(minLength: 0)
                    Text("0")
                    Spacer(minLength: 0)
                    Text("−12")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                // The outer marks level with the knob's centre at either end of its travel.
                .padding(.vertical, 3)
                .frame(width: axisWidth, height: Self.sliderHeight, alignment: .trailing)
                .accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(Array(EqualizerSettings.frequencies.enumerated()), id: \.element) { band, hertz in
                        BandSlider(value: gains[band], label: "\(Int(hertz)) hertz") { setGain($0, band) }
                            .frame(height: Self.sliderHeight)
                            .frame(maxWidth: .infinity)
                    }
                }
                .background {
                    Rectangle().fill(Color(nsColor: .tertiaryLabelColor)).frame(height: 1)
                        .accessibilityHidden(true)
                }
            }
            row(axis: Text("Hz")) { band in
                number(MusicSoundWords.frequency(EqualizerSettings.frequencies[band]))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Equalizer bands")
    }

    private func number(_ text: String) -> some View {
        Text(text).font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
    }

    /// A line of labels in the sliders' columns. The sliders say these themselves.
    private func row(axis: Text, @ViewBuilder cell: @escaping (Int) -> some View) -> some View {
        HStack(spacing: 0) {
            axis.font(.caption).foregroundStyle(.secondary).frame(width: axisWidth, alignment: .trailing)
            ForEach(Array(EqualizerSettings.frequencies.indices), id: \.self) { band in
                cell(band).frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One band: a native vertical slider, ±12 dB filled from 0, in whole decibels.
private struct BandSlider: NSViewRepresentable {
    let value: Double
    let label: String
    let set: (Double) -> Void

    func makeNSView(context: Context) -> BandNSSlider {
        let slider = BandNSSlider()
        slider.isVertical = true
        slider.minValue = EqualizerSettings.gainRange.lowerBound
        slider.maxValue = EqualizerSettings.gainRange.upperBound
        slider.neutralValue = 0
        slider.isContinuous = true
        // Hueless: lilac is for the selection and the primary action.
        slider.trackFillColor = .secondaryLabelColor
        slider.target = slider
        slider.action = #selector(BandNSSlider.dragged)
        slider.setAccessibilityLabel(label)
        return slider
    }

    func updateNSView(_ slider: BandNSSlider, context: Context) {
        slider.onChange = set
        slider.isEnabled = context.environment.isEnabled
        slider.alphaValue = slider.isEnabled ? 1 : 0.4
        slider.show(value)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BandNSSlider, context: Context) -> CGSize? {
        CGSize(width: nsView.intrinsicContentSize.width > 0 ? nsView.intrinsicContentSize.width : 24,
               height: proposal.height ?? 132)
    }
}

/// An `NSSlider` that moves a decibel at a time: by pointer, arrow keys and VoiceOver.
private final class BandNSSlider: NSSlider {
    var onChange: ((Double) -> Void)?

    func show(_ value: Double) {
        if abs(doubleValue - value) > 0.001 { doubleValue = value }
        setAccessibilityValueDescription(MusicSoundWords.spokenGain(value))
    }

    @objc func dragged() { commit(doubleValue) }

    private func commit(_ value: Double) {
        let whole = min(max(value.rounded(), minValue), maxValue)
        show(whole)
        onChange?(whole)
    }

    private func step(by decibels: Double) {
        guard isEnabled else { return }
        commit(doubleValue.rounded() + decibels)
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled, event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else {
            return super.keyDown(with: event)
        }
        switch event.specialKey {
        case .upArrow, .rightArrow: step(by: 1)
        case .downArrow, .leftArrow: step(by: -1)
        case .pageUp: step(by: 3)
        case .pageDown: step(by: -3)
        case .home: step(by: maxValue - minValue)
        case .end: step(by: minValue - maxValue)
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool {
        step(by: 1)
        return isEnabled
    }

    override func accessibilityPerformDecrement() -> Bool {
        step(by: -1)
        return isEnabled
    }
}

/// "Hold to Compare": the bands are bypassed while the pointer holds the button down. From the
/// keyboard or VoiceOver a press switches comparing on and the next press switches it off.
///
/// What this button started it also ends: on release, when the pointer drags away, when it or
/// its window loses focus, and when it leaves the screen.
struct CompareButton: NSViewRepresentable {
    let sound: MusicSoundSettings
    /// Read here so a change from the menu redraws the button.
    let isComparing: Bool

    func makeNSView(context: Context) -> CompareNSButton {
        let button = CompareNSButton()
        button.settings = sound
        return button
    }

    func updateNSView(_ button: CompareNSButton, context: Context) {
        button.isEnabled = context.environment.isEnabled
        button.show(comparing: isComparing)
    }

    static func dismantleNSView(_ button: CompareNSButton, coordinator: ()) {
        button.release()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CompareNSButton, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }
}

final class CompareNSButton: NSButton {
    weak var settings: MusicSoundSettings?
    /// Comparing was switched on here and hasn't been ended.
    private var isMine = false
    private var isHeld = false
    private var observers: [NSObjectProtocol] = []

    init() {
        super.init(frame: .zero)
        bezelStyle = .push
        setButtonType(.momentaryPushIn)
        title = Self.holdTitle
        target = self
        action = #selector(pressed)
        setAccessibilityLabel("Compare without equalizer")
        setAccessibilityRole(.checkBox)
        setAccessibilityHelp("Hear the song without the equalizer’s bands.")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private static let holdTitle = "Hold to Compare"
    private static let stopTitle = "Stop Comparing"

    func show(comparing: Bool) {
        if !comparing { isMine = false }
        // The title holds still under the pointer.
        let next = comparing && !isHeld ? Self.stopTitle : Self.holdTitle
        if title != next {
            title = next
            invalidateIntrinsicContentSize()
        }
        setAccessibilityValue(comparing ? 1 : 0)
    }

    /// Ends a comparison this button started. A latched one (keyboard or VoiceOver) says so,
    /// since nothing else tells the person it ended.
    func release() {
        let endsLatched = !isHeld && isMine && settings?.isComparing == true
        isHeld = false
        guard isMine else { return }
        isMine = false
        settings?.isComparing = false
        if endsLatched { AccessibilityNotification.Announcement("Equalizer back in").post() }
    }

    /// A held Space bar repeats: only the first press switches.
    override func keyDown(with event: NSEvent) {
        if event.isARepeat, event.charactersIgnoringModifiers == " " { return }
        super.keyDown(with: event)
    }

    private func hold(_ down: Bool) {
        highlight(down)
        guard let settings, settings.isComparing != (down && settings.canCompare) else { return }
        isMine = down
        settings.isComparing = down && settings.canCompare
    }

    /// The pointer: comparing lasts as long as the button is held down on it. The loop looks
    /// up a few times a second, so a mouse-up that never arrives (the app or the window lost
    /// focus) can't leave comparing on.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let window else { return }
        let wasKey = window.isKeyWindow
        isHeld = true
        isMine = true
        hold(true)
        while isHeld {
            let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged],
                                        until: Date(timeIntervalSinceNow: 0.1), inMode: .eventTracking, dequeue: true)
            if let next {
                if next.type == .leftMouseUp { break }
                hold(bounds.contains(convert(next.locationInWindow, from: nil)))
            } else if NSEvent.pressedMouseButtons == 0 {
                break
            }
            if !window.isVisible || (wasKey && !window.isKeyWindow) { break }
        }
        highlight(false)
        isMine = true
        release()
        show(comparing: settings?.isComparing ?? false)
    }

    /// Space, Full Keyboard Access and VoiceOver: a switch.
    @objc private func pressed() {
        guard let settings else { return }
        settings.toggleCompare()
        isMine = settings.isComparing
        show(comparing: settings.isComparing)
    }

    override func resignFirstResponder() -> Bool {
        release()
        return super.resignFirstResponder()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { return release() }
        let focusLost: [(Notification.Name, AnyObject?)] = [
            (NSWindow.didResignKeyNotification, window),
            (NSWindow.willCloseNotification, window),
            (NSApplication.didResignActiveNotification, nil),
        ]
        observers = focusLost.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.release() }
            }
        }
    }
}
