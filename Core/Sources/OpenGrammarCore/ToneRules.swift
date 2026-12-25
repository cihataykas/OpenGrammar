import Foundation

/// Where a text is being written: an app, or a site inside a browser.
public struct WritingPlace: Hashable, Codable, Sendable {
    public var bundleID: String
    public var host: String?

    public init(bundleID: String, host: String? = nil) {
        self.bundleID = bundleID
        self.host = host.map { $0.lowercased().replacing(/^www\./, with: "") }
    }

    /// Sites are remembered on their own, whichever browser they are open in.
    public var key: String { host ?? bundleID }
}

/// The tone to offer first in each place. The user's own choices win over the defaults.
public struct ToneRules: Codable, Hashable, Sendable {
    public private(set) var chosen: [String: Tone]

    public init(chosen: [String: Tone] = [:]) { self.chosen = chosen }

    public func tone(for place: WritingPlace) -> Tone {
        chosen[place.key] ?? Self.defaults[place.key] ?? .neutral
    }

    public mutating func set(_ tone: Tone, for place: WritingPlace) { set(tone, forKey: place.key) }

    public mutating func set(_ tone: Tone, forKey key: String) { chosen[key] = tone }

    public mutating func reset(key: String) { chosen[key] = nil }

    public static let defaults: [String: Tone] = [
        "com.apple.mail": .formal,
        "com.microsoft.Outlook": .formal,
        "com.microsoft.Word": .formal,
        "com.apple.iWork.Pages": .formal,
        "com.readdle.smartemail-Mac": .formal,
        "mail.google.com": .formal,
        "outlook.live.com": .formal,
        "outlook.office.com": .formal,
        "linkedin.com": .formal,
        "com.tinyspeck.slackmacgap": .neutral,
        "com.microsoft.teams2": .neutral,
        "app.slack.com": .neutral,
        "teams.microsoft.com": .neutral,
        "net.whatsapp.WhatsApp": .casual,
        "com.apple.MobileSMS": .casual,
        "ru.keepcoder.Telegram": .casual,
        "org.telegram.desktop": .casual,
        "com.hnc.Discord": .casual,
        "web.whatsapp.com": .casual,
        "web.telegram.org": .casual,
        "discord.com": .casual,
        "instagram.com": .casual,
        "x.com": .casual,
    ]
}
