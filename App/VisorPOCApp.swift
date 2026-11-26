import SwiftUI

@main
struct VisorPOCApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading, spacing: 16) {
                Label("Visor nativo", systemImage: "bell")
                    .font(.largeTitle.bold())
                Text("Na Tela de Início, adicione o widget médio Visor nativo. Toque nas setas para alternar entre três lembretes fictícios.")
            }
            .padding(24)
        }
    }
}
