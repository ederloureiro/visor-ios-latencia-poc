import Foundation

struct Block: Codable {
    let title: String
    let project: String
    let company: String
    let start: String
    let work_state: String
}

struct Reminder: Codable {
    let title: String
    let revision: String?
}

struct Snapshot: Codable {
    let current: Block?
    let next: Block?
    let reminders: [Reminder]
    let revision: String?
    let updated: String
}

enum Destinations {
    static let chat = URL(string: "https://chatgpt.com/")!
    static let calendar = URL(string: "https://diario-ia-homologacao-b5f35fee.hoststack.page/#agenda")!
    static let diary = URL(string: "https://diario-ia-homologacao-b5f35fee.hoststack.page/#diary")!

    static func isChat(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "chatgpt.com" && url.user == nil && url.password == nil && url.port == nil
    }
}

struct Pairing: Codable {
    var controlCode: String? = nil
    var chatURL: URL? = nil
    let code: String
    let generation: UUID

    private static func file() throws -> URL {
        let base = "group.br.arq.ederloureiro.visor"
        let groups = Bundle.main.infoDictionary?["ALTAppGroups"] as? [String] ?? []
        let group = groups.first { $0 == base || $0.hasPrefix(base + ".") } ?? base
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw VisorError.group
        }
        var directory = container.appendingPathComponent("VisorPrivado", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        return directory.appendingPathComponent("leitura")
    }

    static func load() throws -> Pairing {
        try JSONDecoder().decode(Self.self, from: Data(contentsOf: file()))
    }

    func save() throws {
        try JSONEncoder().encode(self).write(to: Self.file(), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

enum VisorError: LocalizedError {
    case group, unauthorized, unavailable
    var errorDescription: String? {
        switch self {
        case .group: return "O grupo compartilhado do Visor está indisponível. Reinstale mantendo a extensão."
        case .unauthorized: return "Código recusado. Confira o código de leitura do Windows."
        case .unavailable: return "Visor indisponível. Tente novamente."
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum ControlError: LocalizedError {
    case denied, changed, http(Int)
    var errorDescription: String? {
        switch self {
        case .denied: return "Código de controle recusado. Confira o código de controle do Windows."
        case .changed: return "O item mudou. Atualize o Visor."
        case .http(let status): return "Servidor indisponível (HTTP \(status))."
        }
    }
}

enum VisorAPI {
    private static func sendControl(_ request: URLRequest) async throws {
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (_, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return
        case 401, 403: throw ControlError.denied
        case 409: throw ControlError.changed
        case let status: throw ControlError.http(status)
        }
    }

    static func verifyControl(_ code: String) async throws {
        let url = URL(string: "https://diario-ia-homologacao-b5f35fee.hoststack.page/api/v1/widget/windows/control-access")!
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer " + code, forHTTPHeaderField: "Authorization")
        try await sendControl(request)
    }
    static func command(_ action: String, revision: String, code: String) async throws {
        let url = URL(string: "https://diario-ia-homologacao-b5f35fee.hoststack.page/api/v1/widget/windows/commands")!
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("Bearer " + code, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["action": action, "revision": revision])
        try await sendControl(request)
    }

    static func read(_ code: String) async throws -> Snapshot {
        let url = URL(string: "https://diario-ia-homologacao-b5f35fee.hoststack.page/api/v1/widget/windows")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Bearer " + code, forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 401 || status == 403 { throw VisorError.unauthorized }
        guard status == 200 else { throw VisorError.unavailable }
        return try JSONDecoder().decode(Snapshot.self, from: data)
    }
}



