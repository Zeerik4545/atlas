import SwiftUI

enum Category: String, CaseIterable, Identifiable {
    case all = "All Projects", pinned = "Pinned", salesforce = "Salesforce", mac = "Mac Apps",
         mobile = "Mobile", web = "Web & Node", python = "Python", other = "Other"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .pinned: "star"
        case .salesforce: "cloud"
        case .mac: "macwindow"
        case .mobile: "iphone"
        case .web: "globe"
        case .python: "chevron.left.forwardslash.chevron.right"
        case .other: "folder"
        }
    }
}

enum Kind: String, Hashable, Codable {
    case sfdx, sfManifest, macApp, swiftPackage, xcodeMac, xcodeIOS, android, gradle, flutter,
         reactNative, next, react, electron, vite, node, python, go, rust, git

    var label: String {
        switch self {
        case .sfdx: "Salesforce DX"
        case .sfManifest: "Salesforce Metadata"
        case .macApp: "Mac App (SwiftPM)"
        case .swiftPackage: "Swift Package"
        case .xcodeMac: "Mac App (Xcode)"
        case .xcodeIOS: "iOS App (Xcode)"
        case .android: "Android"
        case .gradle: "Gradle / Java"
        case .flutter: "Flutter"
        case .reactNative: "React Native"
        case .next: "Next.js"
        case .react: "React"
        case .electron: "Electron"
        case .vite: "Vite"
        case .node: "Node.js"
        case .python: "Python"
        case .go: "Go"
        case .rust: "Rust"
        case .git: "Git Repo"
        }
    }

    var symbol: String {
        switch self {
        case .sfdx, .sfManifest: "cloud.fill"
        case .macApp, .xcodeMac: "macwindow"
        case .swiftPackage: "shippingbox.fill"
        case .xcodeIOS, .reactNative, .flutter: "iphone"
        case .android: "smartphone"
        case .gradle: "cup.and.saucer.fill"
        case .next, .vite, .node: "server.rack"
        case .react: "atom"
        case .electron: "bolt.fill"
        case .python: "terminal.fill"
        case .go: "hare.fill"
        case .rust: "gearshape.2.fill"
        case .git: "arrow.triangle.branch"
        }
    }

    var color: Color {
        switch self {
        case .sfdx, .sfManifest: Color(red: 0.00, green: 0.55, blue: 0.85)
        case .macApp, .xcodeMac, .xcodeIOS: Color(red: 0.25, green: 0.35, blue: 0.95)
        case .swiftPackage: Color(red: 0.94, green: 0.32, blue: 0.22)
        case .android: Color(red: 0.13, green: 0.62, blue: 0.35)
        case .gradle: Color(red: 0.05, green: 0.45, blue: 0.45)
        case .flutter: Color(red: 0.01, green: 0.34, blue: 0.61)
        case .reactNative, .react: Color(red: 0.05, green: 0.55, blue: 0.70)
        case .next: Color(red: 0.15, green: 0.15, blue: 0.18)
        case .electron: Color(red: 0.28, green: 0.30, blue: 0.40)
        case .vite: Color(red: 0.45, green: 0.30, blue: 0.90)
        case .node: Color(red: 0.30, green: 0.55, blue: 0.25)
        case .python: Color(red: 0.22, green: 0.43, blue: 0.67)
        case .go: Color(red: 0.00, green: 0.55, blue: 0.68)
        case .rust: Color(red: 0.70, green: 0.28, blue: 0.16)
        case .git: Color(red: 0.42, green: 0.42, blue: 0.46)
        }
    }

    var category: Category {
        switch self {
        case .sfdx, .sfManifest: .salesforce
        case .macApp, .swiftPackage, .xcodeMac: .mac
        case .xcodeIOS, .android, .flutter, .reactNative: .mobile
        case .next, .react, .electron, .vite, .node: .web
        case .python: .python
        case .gradle, .go, .rust, .git: .other
        }
    }
}

/// Salesforce org a project is connected to. Read from the sf CLI's local files (never tokens).
struct OrgInfo: Hashable, Codable {
    var alias: String
    var username: String?
    var isSandbox: Bool?
    var isScratch: Bool = false
    var instanceURL: String?
    var edition: String?

    var envLabel: String? {
        if isScratch { return "Scratch" }
        guard let isSandbox else { return nil }
        return isSandbox ? "Sandbox" : "PROD"
    }
}

struct SFStats: Hashable, Codable {
    var classes = 0, triggers = 0, lwc = 0, aura = 0, flows = 0, objects = 0
    var total: Int { classes + triggers + lwc + aura + flows + objects }
}

struct Project: Identifiable, Hashable, Codable {
    var id: String { url.path }
    let url: URL
    var name: String
    let kind: Kind
    var tags: [String] = []
    var branch: String?
    var modified: Date?
    // Salesforce
    var org: OrgInfo?
    var apiVersion: String?
    var stats: SFStats?
    // Mac apps
    var appName: String?
    var installedApp: URL?
    var hasBuildScript = false

    var displayPath: String {
        url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
}
