import AppKit
import Foundation

enum AccessDenialKind {
    case permission
    case notFound
    case other

    var title: String {
        switch self {
        case .permission: return "Permission denied"
        case .notFound: return "Folder unavailable"
        case .other: return "Cannot read folder"
        }
    }
}

enum AccessError {
    static func kind(for error: Error) -> AccessDenialKind {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain, ns.code == Int(EACCES) || ns.code == Int(EPERM) {
            return .permission
        }
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError:
                return .permission
            case NSFileReadNoSuchFileError, NSFileNoSuchFileError:
                return .notFound
            default:
                break
            }
        }
        let text = error.localizedDescription.lowercased()
        if text.contains("permission") || text.contains("not permitted") || text.contains("denied") {
            return .permission
        }
        if text.contains("no such file") || text.contains("doesn’t exist") || text.contains("doesn't exist") {
            return .notFound
        }
        return .other
    }

    static func message(for error: Error) -> String {
        switch kind(for: error) {
        case .permission:
            return "macOS blocked Systom.IO from reading this folder. Grant Full Disk Access in System Settings → Privacy & Security, then try again."
        case .notFound:
            return "This folder no longer exists or isn’t reachable."
        case .other:
            return error.localizedDescription
        }
    }

    static func openFullDiskAccessSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
        ]
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security") {
            NSWorkspace.shared.open(url)
        }
    }
}
