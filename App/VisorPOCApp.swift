import SwiftUI
import WidgetKit

@main
struct VisorPOCApp: App {
    var body: some Scene { WindowGroup { Setup() } }
}

private struct Setup: View {
    @State private var code = ""
    @Environment(\.openURL) private var openURL
    @State private var controlCode = ""
    @State private var chat = ""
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
                            let pairing = Pairing(controlCode: (try? Pairing.load())?.controlCode, chatURL: (try? Pairing.load())?.chatURL, code: code.trimmingCharacters(in: .whitespacesAndNewlines), generation: UUID())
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
            Section("Controle do bloco") {
                SecureField("Código de controle do Windows", text: $controlCode)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Habilitar controles") {
                    Task {
                        busy = true
                        defer { busy = false }
                        do {
                            guard var pairing = try? Pairing.load() else {
                                message = "Conecte primeiro com o código de leitura."
                                return
                            }
                            let code = controlCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            try await VisorAPI.verifyControl(code)
                            pairing.controlCode = code
                            try pairing.save()
                            controlCode = ""
                            WidgetCenter.shared.reloadTimelines(ofKind: "VisorLatency")
                            message = "Controle verificado na HostStack."
                        } catch { message = error.localizedDescription }
                    }
                }.disabled(busy || controlCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section("Atalho de chat") {
                TextField("Link da conversa no ChatGPT", text: $chat)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Salvar conversa") {
                    do {
                        var pairing = try Pairing.load()
                        let value = chat.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !value.isEmpty {
                            guard let url = URL(string: value), Destinations.isChat(url) else {
                                message = "Use um endereço https://chatgpt.com/."
                                return
                            }
                            pairing.chatURL = url
                        } else { pairing.chatURL = nil }
                        try pairing.save()
                        WidgetCenter.shared.reloadTimelines(ofKind: "VisorLatency")
                        message = "Atalho de chat salvo."
                    } catch { message = "Conecte o Visor antes de salvar a conversa." }
                }
            }
        }
        .onOpenURL { url in
            if Destinations.isChat(url) || url == Destinations.calendar || url == Destinations.diary {
                openURL(url)
            }
        }
        .onAppear {
            if let pairing = try? Pairing.load() { chat = pairing.chatURL?.absoluteString ?? ""; message = "Visor conectado. Use as setas no widget médio." }
        }
    }
}


