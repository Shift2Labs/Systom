import Foundation

@MainActor
final class LauncherStore: ObservableObject {
    @Published var launchers: [Launcher] {
        didSet { save() }
    }

    @Published var lastError: String?

    private let fileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = support.appendingPathComponent("Systom", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("launchers.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([Launcher].self, from: data),
           !decoded.isEmpty {
            launchers = decoded
        } else {
            launchers = Launcher.defaults
            save()
        }
    }

    func add(_ launcher: Launcher) {
        launchers.append(launcher)
    }

    func update(_ launcher: Launcher) {
        guard let index = launchers.firstIndex(where: { $0.id == launcher.id }) else { return }
        launchers[index] = launcher
    }

    func remove(id: UUID) {
        launchers.removeAll { $0.id == id }
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        launchers.move(fromOffsets: source, toOffset: destination)
    }

    func move(id: UUID, direction: Int) {
        guard let index = launchers.firstIndex(where: { $0.id == id }) else { return }
        let newIndex = index + direction
        guard launchers.indices.contains(newIndex) else { return }
        launchers.swapAt(index, newIndex)
    }

    /// Runs the launcher with `{path}` set to `target` (file or directory).
    func run(_ launcher: Launcher, at target: URL) {
        lastError = nil
        let path = target.path
        let command = launcher.resolvedCommand(for: path)

        var isDir: ObjCBool = false
        let cwd: URL
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &isDir), isDir.boolValue {
            cwd = target
        } else {
            cwd = target.deletingLastPathComponent()
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        process.currentDirectoryURL = cwd
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let errData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                lastError = errText?.isEmpty == false
                    ? errText
                    : "Launcher “\(launcher.title)” exited with status \(process.terminationStatus)."
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(launchers)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            lastError = "Failed to save launchers: \(error.localizedDescription)"
        }
    }
}
