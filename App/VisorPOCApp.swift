import SwiftUI
import WidgetKit

@main
struct VisorPOCApp: App {
    var body: some Scene { WindowGroup { Setup() } }
}

private struct Setup: View {
    @State private var code = ""
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        Form {
            Section("Visor do Windows") {
                SecureField("Código de leitura", text: $code)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Conectar ao Visor") {
                    Task {
                        busy = true
                        defer { busy = false }
                        do {
                            let pairing = Pairing(code: code.trimmingCharacters(in: .whitespacesAndNewlines), generation: UUID())
                            let snapshot = try await VisorAPI.read(pairing.code)
                            try pairing.save()
                            code = ""
                            WidgetCenter.shared.reloadTimelines(ofKind: "VisorLatency")
                            message = "Conectado · \(snapshot.reminders.count) lembrete(s). Abra o widget médio na Tela de Início."
                        } catch { message = error.localizedDescription }
                    }
                }.disabled(busy || code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if busy { ProgressView() }
                Text(message).font(.callout)
            }
        }
        .onAppear {
            if (try? Pairing.load()) != nil { message = "Visor conectado. Use as setas no widget médio." }
        }
    }
}
