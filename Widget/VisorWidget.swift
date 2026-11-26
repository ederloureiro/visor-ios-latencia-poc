import AppIntents
import SwiftUI
import WidgetKit

private enum Reminders {
    static let titles = ["Separar amostras de teste", "Revisar planta fictícia", "Arquivar croqui de teste"]
    private static let key = "selectedReminder"

    static var index: Int {
        get { min(max(UserDefaults.standard.integer(forKey: key), 0), titles.count - 1) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

struct SelectReminder: AppIntent {
    static var title: LocalizedStringResource = "Selecionar lembrete"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Posição") var index: Int

    init() {}
    init(index: Int) { self.index = index }

    func perform() async throws -> some IntentResult {
        if Reminders.titles.indices.contains(index) { Reminders.index = index }
        return .result()
    }
}

private struct Entry: TimelineEntry {
    let date: Date
    let index: Int
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, index: 0) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, index: Reminders.index))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now, index: Reminders.index)], policy: .never))
    }
}

private struct ReminderView: View {
    let entry: Entry
    private let count = Reminders.titles.count

    private func arrow(_ symbol: String, label: String, offset: Int) -> some View {
        Button(intent: SelectReminder(index: (entry.index + offset + count) % count)) {
            Image(systemName: symbol)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "bell")
            Text(Reminders.titles[entry.index])
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            arrow("chevron.left", label: "Anterior", offset: -1)
            Text("\(entry.index + 1)/\(count)").font(.caption.monospacedDigit())
            arrow("chevron.right", label: "Próximo", offset: 1)
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { Color(white: 0.16) }
    }
}

@main
struct VisorWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VisorLatency", provider: Provider()) { entry in
            ReminderView(entry: entry)
        }
        .configurationDisplayName("Visor nativo")
        .description("Teste das setas com três lembretes fictícios.")
        .supportedFamilies([.systemMedium])
    }
}
