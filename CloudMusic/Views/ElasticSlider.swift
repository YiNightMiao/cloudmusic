import SwiftUI
import AVFoundation
import MediaPlayer

struct ElasticSlider<Leading: View, Trailing: View>: View {
    let value: Double
    var trackHeight: CGFloat = 7
    var expandedHeight: CGFloat = 13
    var valueAnimation: Animation? = .smooth(duration: 0.2)
    var accessibilityStep = 0.0625
    var onEditingChanged: (Bool) -> Void = { _ in }
    let onChange: (Double) -> Void
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var start: Double?
    @State private var stretch: CGFloat = 0
    @State private var edge = 0
    @State private var lowerHits = 0
    @State private var upperHits = 0

    var body: some View {
        let editing = start != nil
        HStack(spacing: 10) {
            leading()
                .symbolEffect(.bounce.down, value: lowerHits)
                .offset(x: min(stretch, 0))
            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
                let total = width + abs(stretch)
                let fill = min(max(value, 0), 1)
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(editing ? 0.28 : 0.2))
                    Rectangle().fill(.white.opacity(editing ? 1 : 0.62))
                        .frame(width: total * fill)
                        .animation(editing ? nil : valueAnimation, value: fill)
                }
                .frame(width: total, height: (editing ? expandedHeight : trackHeight) * (1 - min(abs(stretch) / 80, 0.22)))
                .clipShape(Capsule())
                .offset(x: min(stretch, 0))
                .frame(width: width, height: geometry.size.height, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if start == nil {
                            start = fill
                            onEditingChanged(true)
                        }
                        let raw = start! + drag.translation.width / width
                        let clamped = min(max(raw, 0), 1)
                        stretch = rubberBand((raw - clamped) * width)
                        let hit = raw >= 1 ? 1 : raw <= 0 ? -1 : 0
                        if hit != edge {
                            if hit == 1 { upperHits += 1 }
                            if hit == -1 { lowerHits += 1 }
                            edge = hit
                        }
                        if clamped != value { onChange(clamped) }
                    }
                    .onEnded { _ in
                        start = nil
                        stretch = 0
                        edge = 0
                        onEditingChanged(false)
                    })
            }
            .frame(height: 30)
            trailing()
                .symbolEffect(.bounce.up, value: upperHits)
                .offset(x: max(stretch, 0))
        }
        .opacity(isEnabled ? 1 : 0.5)
        .scaleEffect(x: editing && !reduceMotion ? 1.025 : 1, y: 1)
        .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.22), value: editing)
        .animation(reduceMotion ? nil : (editing ? .interactiveSpring(duration: 0.16) : .spring(duration: 0.5, bounce: 0.42)), value: stretch)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.55), trigger: lowerHits + upperHits)
        .accessibilityElement(children: .ignore)
        .accessibilityAdjustableAction { direction in
            let delta = direction == .increment ? accessibilityStep : direction == .decrement ? -accessibilityStep : 0
            onEditingChanged(true)
            onChange(min(max(value + delta, 0), 1))
            onEditingChanged(false)
        }
    }

    private func rubberBand(_ overshoot: CGFloat) -> CGFloat {
        guard overshoot != 0 else { return 0 }
        let limit: CGFloat = 18
        let stretched = limit * (1 - 1 / (abs(overshoot) * 0.55 / limit + 1))
        return overshoot < 0 ? -stretched : stretched
    }
}

extension ElasticSlider where Leading == EmptyView, Trailing == EmptyView {
    init(value: Double, valueAnimation: Animation? = .smooth(duration: 0.2), accessibilityStep: Double = 0.0625,
         onEditingChanged: @escaping (Bool) -> Void = { _ in }, onChange: @escaping (Double) -> Void) {
        self.init(value: value, valueAnimation: valueAnimation, accessibilityStep: accessibilityStep,
                  onEditingChanged: onEditingChanged, onChange: onChange,
                  leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

@MainActor @Observable
final class SystemVolume {
    static let shared = SystemVolume()

    private(set) var level = Double(AVAudioSession.sharedInstance().outputVolume)
    @ObservationIgnored weak var volumeView: MPVolumeView?
    @ObservationIgnored var isEditing = false
    @ObservationIgnored private var observation: NSKeyValueObservation?

    private init() {
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            Task { @MainActor in
                guard let self, !self.isEditing else { return }
                self.level = Double(value)
            }
        }
    }

    func set(_ value: Double) {
        level = value
        guard let slider = volumeView.flatMap(Self.slider(in:)) else { return }
        slider.setValue(Float(value), animated: false)
        slider.sendActions(for: .valueChanged)
    }

    private static func slider(in view: UIView) -> UISlider? {
        for subview in view.subviews {
            if let slider = subview as? UISlider ?? slider(in: subview) { return slider }
        }
        return nil
    }
}

struct VolumeSlider: View {
    @State private var volume = SystemVolume.shared

    var body: some View {
        ElasticSlider(value: volume.level,
                      onEditingChanged: { volume.isEditing = $0 },
                      onChange: { volume.set($0) }) {
            Image(systemName: "speaker.fill").font(.caption)
        } trailing: {
            Image(systemName: "speaker.wave.3.fill", variableValue: max(volume.level, 0.01)).font(.caption)
        }
        .foregroundStyle(.white.opacity(0.62))
        .background { HiddenVolumeView(volume: volume).frame(width: 1, height: 1) }
        .accessibilityLabel("音量")
        .accessibilityValue("\(Int((volume.level * 100).rounded()))%")
    }
}

private struct HiddenVolumeView: UIViewRepresentable {
    let volume: SystemVolume

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.alpha = 0.011
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        volume.volumeView = view
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        volume.volumeView = uiView
    }
}
