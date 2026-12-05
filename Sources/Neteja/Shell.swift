import Foundation

/// Executa ordres del sistema fora del fil principal. Mai rep text de l'usuari: totes les ordres són fixes
/// o porten camins que passen per `quote`.
enum Shell {
    struct Output: Sendable {
        var status: Int32
        var stdout: String
        var stderr: String
        var ok: Bool { status == 0 }
        var combined: String {
            [stdout, stderr].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    /// Executa un programa amb arguments (sense passar per cap intèrpret d'ordres).
    static func run(_ executable: String, _ arguments: [String] = [], environment: [String: String]? = nil) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        }
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch {
            return Output(status: -1, stdout: "", stderr: error.localizedDescription)
        }
        // Es llegeixen les dues sortides alhora perquè cap pipe no s'ompli i bloquegi el procés.
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errData = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        return Output(status: process.terminationStatus,
                      stdout: String(decoding: outData, as: UTF8.self),
                      stderr: String(decoding: errData, as: UTF8.self))
    }

    /// Executa una ordre d'intèrpret amb permisos d'administrador: macOS mostra el diàleg de contrasenya.
    /// Només s'ha de cridar com a resposta directa a un clic de l'usuari.
    static func runAsAdmin(_ command: String) -> Output {
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        let result = run("/usr/bin/osascript", ["-e", script])
        if result.stderr.contains("-128") {
            return Output(status: result.status, stdout: "", stderr: L("Cancel·lat per l'usuari."))
        }
        return result
    }

    /// Posa un text entre cometes simples per a l'intèrpret d'ordres.
    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Executa feina que pot bloquejar (disc, processos, diàlegs de permisos de macOS) en una cua de Dispatch,
/// fora del grup de fils de Swift Concurrency: així una carpeta que espera permís no encalla la resta de l'app.
func background<T>(_ qos: DispatchQoS.QoSClass = .userInitiated, _ work: @escaping () -> T) async -> T {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: qos).async { continuation.resume(returning: work()) }
    }
}
