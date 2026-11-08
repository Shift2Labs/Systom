import Foundation

enum FormatterRunner {
    static let commandTimeoutSeconds: TimeInterval = 20

    static func format(
        _ text: String,
        using formatter: ContentFormatter,
        fileURL: URL?
    ) async throws -> String {
        switch formatter.kind {
        case .builtinJSON:
            return try PreviewFormatting.format(text, as: .json)
        case .builtinYAML:
            return try PreviewFormatting.format(text, as: .yaml)
        case .builtinXML:
            return try PreviewFormatting.format(text, as: .xml)
        case .command:
            return try await runCommand(text, formatter: formatter, fileURL: fileURL)
        }
    }

    private static func runCommand(
        _ text: String,
        formatter: ContentFormatter,
        fileURL: URL?
    ) async throws -> String {
        let trimmed = formatter.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw FormatterError.emptyCommand
        }

        let path = fileURL?.path ?? "stdin"
        let shellCommand = formatter.resolvedCommand(for: path)
        let cwd = fileURL?.deletingLastPathComponent()

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let output = try execute(
                        shellCommand: shellCommand,
                        stdin: text,
                        currentDirectory: cwd
                    )
                    continuation.resume(returning: output)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func execute(
        shellCommand: String,
        stdin: String,
        currentDirectory: URL?
    ) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", shellCommand]
        if let currentDirectory {
            process.currentDirectoryURL = currentDirectory
        }

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = errPipe

        try process.run()
        if let data = stdin.data(using: .utf8) {
            inPipe.fileHandleForWriting.write(data)
        }
        try? inPipe.fileHandleForWriting.close()

        let deadline = Date().addingTimeInterval(commandTimeoutSeconds)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            throw FormatterError.timedOut
        }
        process.waitUntilExit()

        let stdout = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if process.terminationStatus != 0 {
            throw FormatterError.commandFailed(
                status: process.terminationStatus,
                stderr: stderr.isEmpty ? stdout.trimmingCharacters(in: .whitespacesAndNewlines) : stderr
            )
        }

        guard !stdout.isEmpty || stderr.isEmpty else {
            throw FormatterError.invalidOutput
        }
        return stdout
    }

    enum FormatterError: LocalizedError {
        case emptyCommand
        case timedOut
        case commandFailed(status: Int32, stderr: String)
        case invalidOutput

        var errorDescription: String? {
            switch self {
            case .emptyCommand:
                return "Formatter command is empty."
            case .timedOut:
                return "Formatter timed out."
            case .commandFailed(let status, let stderr):
                if stderr.isEmpty {
                    return "Formatter exited with status \(status)."
                }
                return stderr
            case .invalidOutput:
                return "Formatter produced no output."
            }
        }
    }
}
