import AppIntents
import SwiftUI
import WidgetKit

private let storage = UserDefaults.standard

private struct Cached: Codable {
    let generation: UUID
    let snapshot: Snapshot
    let fetched: Date

    static func load(_ pairing: Pairing) -> Cached? {
        guard let data = storage.data(forKey: "snapshot"),
              let cached = try? JSONDecoder().decode(Self.self, from: data),
              cached.generation == pairing.generation else { return nil }
        return cached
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
        storage.removeObject(forKey: "armedReminder")
        storage.set(index, forKey: "selection")
        storage.set(Date.now, forKey: "lastTap")
        return .result()
    }
}

struct CompleteReminder: AppIntent {
    static var title: LocalizedStringResource = "Concluir lembrete"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    @Parameter(title: "Ocorrência") var revision: String
    @Parameter(title: "Confirmar") var confirm: Bool
    init() {}
    init(_ revision: String, confirm: Bool) { self.revision = revision; self.confirm = confirm }

    func perform() async throws -> some IntentResult {
        let pairing = try Pairing.load()
        guard let code = pairing.controlCode, let cached = Cached.load(pairing),
              Entry(cached).selectedRevision == revision else { return .result() }
        storage.set(Date.now, forKey: "lastTap")
        if !confirm {
            storage.set(revision, forKey: "armedReminder")
            storage.set(Date.now.addingTimeInterval(15), forKey: "reminderDeadline")
            return .result()
        }
        let armed = storage.string(forKey: "armedReminder")
        storage.removeObject(forKey: "armedReminder")
        guard armed == revision, let end = storage.object(forKey: "reminderDeadline") as? Date,
              end > .now else { return .result() }
        do {
            try await VisorAPI.command("reminder_done", revision: revision, code: code)
            storage.set("hourglass", forKey: "reminderStatus")
            storage.removeObject(forKey: "reminderError")
        } catch {
            let explanation: String
            switch error {
            case ControlError.denied: explanation = "Confira o código de controle no app"
            case ControlError.changed:
                explanation = "O lembrete mudou. Atualizando…"
                storage.removeObject(forKey: "lastTap")
                storage.set(true, forKey: "refreshReminderConflict")
            case ControlError.http(let status): explanation = "Servidor indisponível (\(status))"
            default: explanation = "Falha de conexão. Tente novamente."
            }
            storage.set(explanation, forKey: "reminderError")
            storage.set("exclamationmark.circle", forKey: "reminderStatus")
        }
        storage.set(Date.now, forKey: "reminderSentTime")
        storage.set(revision, forKey: "sentReminder")
        storage.set(Date.now, forKey: "messageTime")
        return .result()
    }
}

struct RefreshVisor: AppIntent {
    static var title: LocalizedStringResource = "Atualizar Visor"
    static var isDiscoverable: Bool = false
    func perform() async throws -> some IntentResult {
        storage.set(true, forKey: "refreshReminderConflict")
        return .result()
    }
}

struct ControlBlock: AppIntent {
    static var title: LocalizedStringResource = "Controlar bloco"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = false
    @Parameter(title: "Ação") var action: String
    @Parameter(title: "Bloco") var revision: String
    init() {}
    init(_ action: String, _ revision: String) { self.action = action; self.revision = revision }

    func perform() async throws -> some IntentResult {
        guard let code = try Pairing.load().controlCode else { return .result() }
        if action == "advance" {
            storage.set(revision, forKey: "confirmRevision")
            storage.set(Date.now, forKey: "confirmTime")
            return .result()
        }
        if action == "confirm" {
            guard storage.string(forKey: "confirmRevision") == revision,
                  let date = storage.object(forKey: "confirmTime") as? Date,
                  date.addingTimeInterval(20) > .now else {
                storage.removeObject(forKey: "confirmRevision")
                return .result()
            }
        }
        storage.removeObject(forKey: "confirmRevision")
        do {
            try await VisorAPI.command(action == "confirm" ? "advance" : action, revision: revision, code: code)
            storage.set("Aguardando Windows", forKey: "commandMessage")
        } catch { storage.set("Confira a conexão e o código", forKey: "commandMessage") }
        storage.set(Date.now, forKey: "blockSentTime")
        storage.set(revision, forKey: "messageRevision")
        storage.set(Date.now, forKey: "messageTime")
        return .result()
    }
}

private struct Entry: TimelineEntry {
    var date = Date.now
    var selectedRevision: String? {
        guard let rows = snapshot?.reminders, rows.indices.contains(index) else { return nil }
        return rows[index].revision
    }
    let armed = storage.string(forKey: "armedReminder")
    let deadline = storage.object(forKey: "reminderDeadline") as? Date ?? .distantPast
    let sent = storage.string(forKey: "sentReminder")
    let sentTime = storage.object(forKey: "reminderSentTime") as? Date ?? .distantPast
    let reminderError = storage.string(forKey: "reminderError")
    let status = storage.string(forKey: "reminderStatus")

    var nextStart: Date? {
        guard let stamp = snapshot?.next?.start else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Sao_Paulo")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.date(from: String(stamp.prefix(16)))
    }
    var entries: [Entry] {
        var dates = Set<Date>()
        if armed != nil, armed == selectedRevision, deadline > date { dates.insert(deadline) }
        for key in ["reminderSentTime", "blockSentTime"] {
            if let sent = storage.object(forKey: key) as? Date, sent.addingTimeInterval(100) > date {
                dates.insert(sent.addingTimeInterval(100))
            }
        }
        if let nextStart, nextStart > date { dates.insert(nextStart) }
        return [self] + dates.sorted().map { boundary in
            var entry = self
            entry.date = boundary
            return entry
        }
    }
    func refresh(by requested: Date) -> Date {
        guard let nextStart, nextStart > date else { return requested }
        return min(requested, nextStart)
    }
    var snapshot: Snapshot?
    var index = 0
    var message = ""
    let chat = (try? Pairing.load())?.chatURL ?? Destinations.chat
    let canControl = (try? Pairing.load())?.controlCode != nil
    let confirmRevision = (storage.object(forKey: "confirmTime") as? Date ?? .distantPast).addingTimeInterval(20) > .now ? storage.string(forKey: "confirmRevision") : nil
    var commandMessage: String? {
        guard storage.string(forKey: "messageRevision") == snapshot?.revision,
              (storage.object(forKey: "blockSentTime") as? Date ?? .distantPast).addingTimeInterval(100) > date else { return nil }
        return storage.string(forKey: "commandMessage")
    }
    var offline = false

    init(_ cached: Cached? = nil, message: String = "", offline: Bool = false) {
        snapshot = cached?.snapshot
        let count = snapshot?.reminders.count ?? 0
        index = min(max(0, storage.integer(forKey: "selection")), max(0, count - 1))
        self.message = message
        self.offline = offline
    }
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(message: "Visor do Windows") }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let cached = (try? Pairing.load()).flatMap(Cached.load)
        completion(context.isPreview ? placeholder(in: context) : Entry(cached, message: "Conecte o Visor no app."))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            guard let pairing = try? Pairing.load() else {
                completion(Timeline(entries: [Entry(message: "Abra o app Visor POC e informe o código de leitura.")], policy: .after(.now.addingTimeInterval(900))))
                return
            }
            let cached = Cached.load(pairing)
            let recentlySent = (storage.object(forKey: "messageTime") as? Date ?? .distantPast).addingTimeInterval(120) > .now
            let interval: TimeInterval = recentlySent ? 20 : 300
            let lastTap = storage.object(forKey: "lastTap") as? Date ?? .distantPast
            let forceRefresh = storage.bool(forKey: "refreshReminderConflict")
            storage.removeObject(forKey: "refreshReminderConflict")
            if !forceRefresh, let cached, (lastTap.addingTimeInterval(8) > .now || (Entry(cached).nextStart ?? .distantFuture) > .now), cached.fetched.addingTimeInterval(interval) > .now || lastTap.addingTimeInterval(8) > .now {
                let due = cached.fetched.addingTimeInterval(interval)
                completion(Timeline(entries: Entry(cached, offline: due < .now).entries, policy: .after(Entry(cached).refresh(by: max(due, .now.addingTimeInterval(10))))))
                return
            }
            let entry: Entry
            do {
                let snapshot = try await VisorAPI.read(pairing.code)
                let fresh = Cached(generation: pairing.generation, snapshot: snapshot, fetched: .now)
                if let encoded = try? JSONEncoder().encode(fresh) { storage.set(encoded, forKey: "snapshot") }
                entry = Entry(fresh)
            } catch VisorError.unauthorized {
                storage.removeObject(forKey: "snapshot")
                entry = Entry(message: "Código recusado. Reconecte pelo app.")
            } catch {
                entry = Entry(cached, message: "HostStack indisponível.", offline: true)
            }
            completion(Timeline(entries: entry.entries, policy: .after(entry.refresh(by: .now.addingTimeInterval(interval)))))
        }
    }
}

private struct VisorView: View {
    let entry: Entry
    let accent = Color(red: 0.84, green: 0.77, blue: 0.96)

    private func light(_ name: String) -> Color {
        let name = name.lowercased()
        if name.contains("ederloureiro") { return .orange }
        if name.contains("loba") { return accent }
        if name.contains("chromix") { return .white }
        return .green
    }

    private func arrow(_ symbol: String, _ label: String, _ index: Int) -> some View {
        Button(intent: SelectReminder(index: index)) {
            Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(accent).accessibilityLabel(Text(label))
    }

    private func control(_ action: String, _ revision: String, _ symbol: String, _ label: String) -> some View {
        Button(intent: ControlBlock(action, revision)) {
            Image(systemName: symbol).frame(width: 40, height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(accent).accessibilityLabel(Text(label))
    }

    private func shortcut(_ image: String, _ label: String, _ url: URL) -> some View {
        Link(destination: url) {
            Image(image).renderingMode(.template).resizable().scaledToFit()
                .frame(width: 21, height: 21)
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle())
        }.accessibilityLabel(Text(label))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let snapshot = entry.snapshot {
                HStack(spacing: 5) {
                    Text("PRÓXIMO").font(.caption2.bold()).foregroundStyle(accent)
                    if let next = snapshot.next, let start = entry.nextStart, start > entry.date {
                        Text(String(next.start.dropFirst(11).prefix(5)) + " · " + next.title)
                    } else { Text(snapshot.next == nil ? "Agenda livre" : "Aguardando atualização") }
                    Spacer(minLength: 0)
                    if entry.offline { Image(systemName: "clock.badge.exclamationmark").accessibilityLabel("Última leitura salva") }
                }.font(.footnote.weight(.regular)).foregroundStyle(.white.opacity(0.82)).lineLimit(1).padding(.horizontal, 8).padding(.top, 6)
                Divider()
                let current = snapshot.current
                HStack(spacing: 6) {
                    let color = light(current?.company ?? "")
                    Circle().fill(color).frame(width: 9, height: 9)
                        .background {
                            Circle().fill(RadialGradient(colors: [color.opacity(0.85), color.opacity(0.32), .clear],
                                                         center: .center, startRadius: 2, endRadius: 11))
                                .frame(width: 22, height: 22)
                        }
                    Text(current?.company.nonEmpty ?? "AGENDA").fontWeight(.bold)
                    Text(current?.project.nonEmpty ?? current?.title ?? "Sem atividade programada")
                    if let revision = snapshot.revision, let state = current?.work_state,
                       ["paused", "active"].contains(state) {
                        Spacer(minLength: 0)
                        if !entry.canControl {
                            Link(destination: URL(string: "visor-control://setup")!) {
                                HStack(spacing: 9) {
                                    Image(systemName: state == "paused" ? "play" : "pause")
                                    Image(systemName: "forward.end")
                                    Image(systemName: "lock.fill").font(.caption2)
                                }.foregroundStyle(accent).frame(minHeight: 32)
                            }.accessibilityLabel("Abrir o app para habilitar os controles")
                        } else if let message = entry.commandMessage {
                            Button(intent: RefreshVisor()) { Label(message, systemImage: "arrow.clockwise").font(.caption2) }.buttonStyle(.plain)
                        }
                        else if entry.confirmRevision == revision {
                            Text("Avançar?").font(.caption2)
                            control("confirm", revision, "checkmark", "Confirmar avanço")
                        } else {
                            let paused = state == "paused"
                            control(paused ? "resume" : "pause", revision, paused ? "play" : "pause", paused ? "Retomar" : "Pausar")
                            control("advance", revision, "forward.end", "Avançar")
                        }
                    } else if let state = current?.work_state, ["paused", "suspended"].contains(state) {
                        Image(systemName: state == "paused" ? "pause.fill" : "hand.raised.fill")
                    }
                }.font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.leading, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                let reminders = snapshot.reminders
                HStack(spacing: 0) {
                    if entry.canControl, let revision = entry.selectedRevision {
                        let confirm = entry.armed == revision && entry.deadline > entry.date
                        let recent = entry.sent == revision && entry.sentTime.addingTimeInterval(100) > entry.date
                        let symbol = confirm ? "checkmark" : (recent ? entry.status ?? "bell" : "bell")
                        if recent && entry.status == "hourglass" {
                            Button(intent: RefreshVisor()) {
                                Image(systemName: "hourglass").frame(width: 44, height: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).foregroundStyle(accent).accessibilityLabel("Atualizar estado no Windows")
                        } else {
                        Button(intent: CompleteReminder(revision, confirm: confirm)) {
                            Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(accent)

                        .accessibilityLabel(Text(confirm ? "Confirmar conclusão" : (recent && entry.status == "hourglass" ? "Aguardando Windows" : "Concluir lembrete")))
                        }
                    } else {
                        Image(systemName: "bell").foregroundStyle(accent).frame(width: 44)
                    }
                    let showError = entry.armed != entry.selectedRevision && entry.sent == entry.selectedRevision && entry.sentTime.addingTimeInterval(100) > entry.date
                    Text(showError && entry.reminderError != nil ? entry.reminderError! : (reminders.isEmpty ? "Sem lembretes" : reminders[entry.index].title))
                        .font(.subheadline).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    if reminders.count > 1 {
                        arrow("chevron.left", "Lembrete anterior", (entry.index + reminders.count - 1) % reminders.count)
                        Text("\(entry.index + 1)/\(reminders.count)").font(.caption2.monospacedDigit())
                        arrow("chevron.right", "Próximo lembrete", (entry.index + 1) % reminders.count)
                    }
                }.padding(.trailing, 8).frame(minHeight: 44).background(.white.opacity(0.09), in: Capsule())
                HStack(spacing: 4) {
                    shortcut("chat", "Chat", entry.chat)
                    shortcut("calendar", "Calendário", Destinations.calendar)
                    shortcut("diary", "Diário", Destinations.diary)
                }
            } else { Text(entry.message).font(.callout) }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .privacySensitive()
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { Color(white: 0.15).opacity(0.86) }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

@main
struct VisorWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VisorLatency", provider: Provider()) { VisorView(entry: $0) }
            .configurationDisplayName("Visor nativo")
            .description("Bloco atual, próximo bloco e lembretes do Windows.")
            .contentMarginsDisabled()
            .supportedFamilies([.systemMedium])
    }
}





