import AppKit
import Foundation

/// Checks GitHub Releases for a newer Systom.IO version.
/// Downloads open in the browser / DMG — silent replace needs Developer ID (#5).
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    struct ReleaseInfo: Equatable {
        let tag: String
        let version: String
        let htmlURL: URL
        let dmgURL: URL?
        let notes: String?
    }

    @Published private(set) var availableUpdate: ReleaseInfo?
    @Published private(set) var lastError: String?
    @Published private(set) var isChecking = false
    @Published var showUpdateAlert = false
    @Published var showUpToDateAlert = false

    private let repoAPI = URL(string: "https://api.github.com/repos/Shift2Labs/Systom.IO/releases/latest")!
    private let checkInterval: TimeInterval = 3 * 60 * 60
    private var timer: Timer?
    private var manualCheck = false

    private enum Keys {
        static let skippedVersion = "systom.skippedUpdateVersion"
        static let lastCheck = "systom.lastUpdateCheck"
    }

    private var skippedVersion: String? {
        get { UserDefaults.standard.string(forKey: Keys.skippedVersion) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.skippedVersion) }
    }

    func start() {
        // Launch check shortly after startup (non-blocking).
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.checkForUpdates(manual: false)
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForUpdates(manual: false)
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func checkForUpdates(manual: Bool) {
        guard !isChecking else { return }
        manualCheck = manual
        isChecking = true
        lastError = nil
        if manual {
            showUpToDateAlert = false
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                let release = try await self.fetchLatestRelease()
                self.isChecking = false
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Keys.lastCheck)

                let current = self.currentVersion
                if Self.compareVersions(release.version, current) == .orderedDescending {
                    if !manual, self.skippedVersion == release.version {
                        self.availableUpdate = nil
                        return
                    }
                    self.availableUpdate = release
                    self.showUpdateAlert = true
                } else {
                    self.availableUpdate = nil
                    if manual {
                        self.showUpToDateAlert = true
                    }
                }
            } catch {
                self.isChecking = false
                self.lastError = error.localizedDescription
                // Quiet on background failures; surface lightly on manual checks.
                if manual {
                    self.showUpToDateAlert = false
                    let alert = NSAlert()
                    alert.messageText = "Couldn’t check for updates"
                    alert.informativeText = error.localizedDescription
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: "OK")
                    alert.runModal()
                }
            }
        }
    }

    func skipAvailableUpdate() {
        if let version = availableUpdate?.version {
            skippedVersion = version
        }
        showUpdateAlert = false
    }

    func remindLater() {
        showUpdateAlert = false
    }

    func openDownload() {
        guard let release = availableUpdate else { return }
        showUpdateAlert = false
        let url = release.dmgURL ?? release.htmlURL
        NSWorkspace.shared.open(url)
    }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private func fetchLatestRelease() async throws -> ReleaseInfo {
        var request = URLRequest(url: repoAPI)
        request.setValue("Systom.IO/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(
                domain: "Systom",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "GitHub returned HTTP \(http.statusCode)."]
            )
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let tag = (json["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !tag.isEmpty else {
            throw NSError(
                domain: "Systom",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "No release tag found."]
            )
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let html = (json["html_url"] as? String).flatMap(URL.init(string:))
            ?? URL(string: "https://github.com/Shift2Labs/Systom.IO/releases/latest")!
        let notes = json["body"] as? String
        var dmgURL: URL?
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String,
                   name.lowercased().hasSuffix(".dmg"),
                   let urlString = asset["browser_download_url"] as? String,
                   let url = URL(string: urlString) {
                    dmgURL = url
                    break
                }
            }
        }
        return ReleaseInfo(tag: tag, version: version, htmlURL: html, dmgURL: dmgURL, notes: notes)
    }

    /// Compare dotted numeric versions (`1.2.0` vs `1.10.0`). Non-numeric segments sort as 0.
    nonisolated static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(left.count, right.count)
        for i in 0..<count {
            let a = i < left.count ? left[i] : 0
            let b = i < right.count ? right[i] : 0
            if a != b {
                return a < b ? .orderedAscending : .orderedDescending
            }
        }
        return .orderedSame
    }
}
