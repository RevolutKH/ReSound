import SwiftUI

/// Equalizzatore a 6 bande: cursori verticali come su un mixer, preimpostazioni come memorie.
struct EqualizerPanel: View {
    @State private var enabled: Bool
    @State private var gains: [Float]

    init() {
        let state = EqualizerSettings.shared.snapshot()
        _enabled = State(initialValue: state.enabled)
        _gains = State(initialValue: state.gains)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Equalizzatore")
                    Text("Vale per musica, podcast e radio")
                        .font(.doto(12))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                HardKey(size: 52, accessibilityLabel: "Equalizzatore", action: {
                    enabled.toggle()
                    EqualizerSettings.shared.setEnabled(enabled)
                }) {
                    VStack(spacing: 5) {
                        Text(enabled ? "ON" : "OFF").font(.doto(11, black: true))
                        LED(on: enabled)
                    }
                }
                .accessibilityValue(enabled ? "attivo" : "spento")
            }

            HStack(spacing: 6) {
                ForEach(EqualizerSettings.presets) { preset in
                    let selected = gains == preset.gains
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { gains = preset.gains }
                        EqualizerSettings.shared.setGains(preset.gains)
                        if !enabled {
                            enabled = true
                            EqualizerSettings.shared.setEnabled(true)
                        }
                    } label: {
                        VStack(spacing: 5) {
                            Text(preset.name).font(.doto(10, black: true)).lineLimit(1).minimumScaleFactor(0.7)
                            LED(on: selected && enabled)
                        }
                    }
                    .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 12, latched: selected && enabled))
                    .frame(height: 48)
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(alignment: .top, spacing: 0) {
                ForEach(gains.indices, id: \.self) { index in
                    VStack(spacing: 8) {
                        Text(label(gains[index]))
                            .font(.doto(11, black: true))
                            .foregroundStyle(gains[index] == 0 ? Theme.textTertiary : Theme.accent)
                        EQFader(value: Binding(
                            get: { gains[index] },
                            set: { value in
                                gains[index] = value
                                EqualizerSettings.shared.setGains(gains)
                            }))
                        Text(EqualizerSettings.labels[index])
                            .font(.doto(10, black: true))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .opacity(enabled ? 1 : 0.45)
            .disabled(!enabled)

            Text("Trascina i cursori; doppio tocco su un cursore per riportarlo a zero.")
                .font(.doto(11))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func label(_ value: Float) -> String {
        if value == 0 { return "0" }
        return String(format: value == value.rounded() ? "%+.0f" : "%+.1f", value)
    }
}

/// Cursore verticale: binario incassato con la tacca dello zero e un tasto da trascinare.
struct EQFader: View {
    @Binding var value: Float
    private let height: CGFloat = 150
    private let knobHeight: CGFloat = 22
    @State private var lastStep = 0

    var body: some View {
        let range = EqualizerSettings.range
        let fraction = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
        let travel = height - knobHeight
        ZStack(alignment: .top) {
            // Binario
            Capsule()
                .fill(LinearGradient(colors: [Theme.wellTop, Theme.wellBottom], startPoint: .top, endPoint: .bottom))
                .frame(width: 8, height: height)
                .overlay(Capsule().strokeBorder(Color.black.opacity(0.6), lineWidth: 1))
            // Tacche
            ForEach(0..<5) { i in
                Rectangle()
                    .fill(i == 2 ? Theme.textSecondary : Theme.textTertiary.opacity(0.5))
                    .frame(width: i == 2 ? 26 : 16, height: 1)
                    .offset(y: knobHeight / 2 + travel * CGFloat(i) / 4)
            }
            // Parte "accesa" fra lo zero e il valore
            let zeroY = knobHeight / 2 + travel / 2
            let valueY = knobHeight / 2 + travel * (1 - fraction)
            Capsule()
                .fill(Theme.accent)
                .frame(width: 4, height: abs(valueY - zeroY))
                .offset(y: min(valueY, zeroY))
                .shadow(color: Theme.accent.opacity(0.7), radius: 4)
            // Tasto
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: [Theme.chassisTop, Theme.chassisBottom], startPoint: .top, endPoint: .bottom))
                .overlay(Rectangle().fill(Theme.ink.opacity(0.7)).frame(height: 2))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
                .frame(width: 34, height: knobHeight)
                .shadow(color: .black.opacity(0.6), radius: 4, y: 3)
                .offset(y: travel * (1 - fraction))
        }
        .frame(width: 40, height: height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let y = min(max(drag.location.y - knobHeight / 2, 0), travel)
                    let raw = range.upperBound - Float(y / travel) * (range.upperBound - range.lowerBound)
                    let snapped = (raw * 2).rounded() / 2
                    if snapped != value { value = snapped }
                    let step = Int(snapped.rounded())
                    if step != lastStep {
                        lastStep = step
                        Haptics.play(.tick)
                    }
                }
        )
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            value = 0
            Haptics.play(.medium)
        })
        .accessibilityElement()
        .accessibilityValue("\(value) decibel")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + 1, range.upperBound)
            case .decrement: value = max(value - 1, range.lowerBound)
            @unknown default: break
            }
        }
    }
}
