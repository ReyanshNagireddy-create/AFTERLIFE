#if DEBUG
import SwiftUI

/// All six skies and every minute between them. Development builds only: the app itself always follows the clock.
struct SkyPreview: View {
    @State private var phase = SkyPhase.dawn
    @State private var minute = 360.0
    @State private var followsMinute = false

    var body: some View {
        SkyView(waterline: 0.46, phase: phase, minute: followsMinute ? minute : nil).ignoresSafeArea()
            .overlay(alignment: .bottom) {
                VStack(spacing: 14) {
                    // Names are for development, so they stay in English.
                    Text(verbatim: followsMinute ? "\(Phrase.time(minuteOfDay: Int(minute))), nearest \(SkyConfiguration.phase(minute: Int(minute)).rawValue)" : phase.rawValue.capitalized).font(.headline)
                    Slider(value: Binding(get: { minute }, set: { minute = $0; followsMinute = true }), in: 0...1439, step: 1).accessibilityLabel(Text(verbatim: "Time of day"))
                    FlowLayout(spacing: 8) {
                        ForEach(SkyPhase.allCases) { item in
                            ChoiceChip(title: item.rawValue.capitalized, isSelected: !followsMinute && phase == item) { phase = item; minute = Double(item.minute); followsMinute = false }.accessibilityIdentifier("sky.\(item.rawValue)")
                        }
                    }
                    let quality = SkyQualityManager.shared.quality(reduceMotion: false, isActive: false)
                    Text(verbatim: "Asked for \(quality.framesPerSecond) fps at \(quality.scale.formatted()) scale. Measure the real rate in Instruments.").font(.footnote).foregroundStyle(Palette.secondary)
                }
                .padding(20).glass(in: .rect(cornerRadius: Metrics.corner, style: .continuous)).padding(16)
            }
            .foregroundStyle(Palette.ink).environment(\.colorScheme, .dark).environment(\.isOnSky, true)
            .navigationTitle(Text(verbatim: "Skies")).navigationBarTitleDisplayMode(.inline)
    }
}
#endif
