import AVFoundation
import SwiftUI

/// Tasto CATENA: tutti i dati del suono, dalla sorgente all'uscita.
/// Onesto: se qualcosa converte o comprime il segnale, il LED lo dice.
struct CatenaView: View {
    let song: Song?
    @Environment(\.dismiss) private var dismiss
    @State private var route = RouteInfo.current()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("CATENA")
                        .font(.doto(26, black: true))
                    Spacer()
                    HardKey(accessibilityLabel: "Chiudi", action: { dismiss() }) {
                        Image(systemName: "chevron.down").font(.system(size: 17, weight: .bold))
                    }
                }

                panel("CATENA DEL SEGNALE") {
                    HStack(alignment: .top, spacing: 0) {
                        node("FILE", sourceShort, fileLED)
                        link(fileLED)
                        node("SERVER", "originale", .green)
                        link(.green)
                        node("iPHONE", route.sampleRateText, phoneLED)
                        link(phoneLED)
                        node("USCITA", route.kindShort, route.led)
                    }
                    Text("VERDE intatto · ARANCIO convertito · ROSSO compresso")
                        .font(.doto(10))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.top, 8)
                }

                panel("SORGENTE") {
                    row("Formato", (song?.suffix ?? "—").uppercased())
                    row("Risoluzione", resolutionText)
                    row("Bitrate", song?.bitRate.map { "\($0) kbps" } ?? "—")
                }

                panel("PERCORSO") {
                    row("Conversione sul server", "nessuna")
                    row("Equalizzatore", "spento")
                    row("Crossfade", "spento")
                }

                panel("USCITA iOS") {
                    row("Dispositivo", route.name)
                    row("Tipo", route.kind)
                    row("Frequenza uscita", route.sampleRateText)
                    row("Buffer", String(format: "%.1f ms", route.bufferMs))
                    row("Latenza", String(format: "%.0f ms", route.latencyMs))
                }
            }
            .padding(20)
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
            route = RouteInfo.current()
        }
    }

    private enum LEDState { case green, orange, red }

    private var sourceShort: String {
        guard let depth = song?.bitDepth, let rate = song?.samplingRate else { return (song?.suffix ?? "—").uppercased() }
        return "\(depth)·\(RouteInfo.khz(Double(rate)))"
    }

    private var resolutionText: String {
        guard let depth = song?.bitDepth, let rate = song?.samplingRate else { return "—" }
        return "\(depth) bit · \(RouteInfo.khz(Double(rate))) kHz"
    }

    private var fileLED: LEDState {
        let lossless = ["flac", "alac", "wav", "aiff", "aif"].contains((song?.suffix ?? "").lowercased())
        return lossless ? .green : .orange
    }

    private var phoneLED: LEDState {
        guard let rate = song?.samplingRate else { return .orange }
        return abs(route.sampleRate - Double(rate)) < 1 ? .green : .orange
    }

    private func color(_ state: LEDState) -> Color {
        switch state {
        case .green: return Theme.ledGreen
        case .orange: return Theme.accent
        case .red: return Theme.ledRed
        }
    }

    private func node(_ title: String, _ value: String, _ state: LEDState) -> some View {
        VStack(spacing: 6) {
            LED(on: true, color: color(state), size: 8)
            Text(title).font(.doto(11, black: true))
            Text(value).font(.doto(10)).foregroundStyle(Theme.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(width: 72)
    }

    private func link(_ state: LEDState) -> some View {
        Rectangle().fill(color(state).opacity(0.5)).frame(height: 2).padding(.top, 3).frame(maxWidth: .infinity)
    }

    private func panel<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.doto(11, black: true)).tracking(2.5).foregroundStyle(Theme.accent)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .recessed(cornerRadius: 18)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value)
        }
        .font(.doto(12, black: true))
    }

    private struct RouteInfo {
        var name: String
        var kind: String
        var kindShort: String
        var led: LEDState
        var sampleRate: Double
        var bufferMs: Double
        var latencyMs: Double

        var sampleRateText: String { "\(Self.khz(sampleRate)) kHz" }

        static func khz(_ hz: Double) -> String {
            let k = hz / 1000
            return k == k.rounded() ? String(Int(k)) : String(format: "%.1f", k)
        }

        static func current() -> RouteInfo {
            let session = AVAudioSession.sharedInstance()
            let output = session.currentRoute.outputs.first
            let type = output?.portType ?? AVAudioSession.Port(rawValue: "")
            let kind: String
            let short: String
            let led: LEDState
            switch type {
            case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP:
                kind = "Bluetooth (compresso)"; short = "BT"; led = .red
            case .airPlay:
                kind = "AirPlay"; short = "AIRPLAY"; led = .orange
            case .usbAudio:
                kind = "DAC USB"; short = "USB"; led = .green
            case .headphones, .lineOut:
                kind = "Cuffie / linea"; short = "CAVO"; led = .green
            case .builtInSpeaker:
                kind = "Altoparlante"; short = "SPEAKER"; led = .orange
            default:
                kind = type.rawValue.isEmpty ? "—" : type.rawValue; short = "—"; led = .orange
            }
            return RouteInfo(name: output?.portName ?? "—", kind: kind, kindShort: short, led: led,
                             sampleRate: session.sampleRate,
                             bufferMs: session.ioBufferDuration * 1000,
                             latencyMs: session.outputLatency * 1000)
        }
    }
}
