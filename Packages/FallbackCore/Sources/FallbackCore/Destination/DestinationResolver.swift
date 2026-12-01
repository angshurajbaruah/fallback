import Foundation

/// Where a send went: a stable key plus the label the user sees (PRD 9.5, FR-5).
public struct Destination: Sendable, Equatable {
    public enum Source: String, Sendable { case rule, user, fallback }
    public var key: String
    public var label: String
    public var source: Source

    public init(key: String, label: String, source: Source) {
        self.key = key; self.label = label; self.source = source
    }
}

/// Turns a URL, tab or window title and app into a Destination, using Resources/destinations.json.
public struct DestinationResolver: Sendable {
    struct Rules: Decodable {
        var web: [Rule]
        var apps: [AppRule]
        var multiPartSuffixes: [String]
        /// Browsers: a send from one of these without a usable page address is a genuinely unknown destination.
        var browsers: [String]?
        /// P-1: addresses at these domains are people, not companies (gmail.com, icloud.com…).
        var personalMailDomains: [String]?
    }

    /// Regexes may capture `(?<label>…)`; a rule applies when every regex it has matches, except
    /// `title`, which falls back to `fallback` when it doesn't match.
    struct Rule: Decodable {
        var id: String
        var host: String
        var path: String?
        var title: String?
        var fixed: String?
        var fallback: String?
        var titleCase: Bool?
    }

    struct AppRule: Decodable {
        var id: String
        var bundleIDs: [String]
        var title: String
        var labelPrefix: String?
    }

    private let rules: Rules

    public init(json: Data) throws {
        rules = try JSONDecoder().decode(Rules.self, from: json)
    }

    public func resolve(url: String?, title: String?, appBundleID: String, appName: String) -> Destination {
        if let url, let parsed = URL(string: url), let host = parsed.host()?.lowercased(), !host.isEmpty {
            return web(host: host, path: parsed.path(), title: title ?? "") ?? domain(host)
        }
        // A page saved on this Mac has no domain: name it by its title ("Acme · Careers" → Acme).
        if let url, url.hasPrefix("file://"), let first = title?.components(separatedBy: " · ").first?
            .trimmingCharacters(in: .whitespaces), !first.isEmpty {
            return Destination(key: "page:\(first.lowercased())", label: first, source: .fallback)
        }
        if let title, let found = app(bundleID: appBundleID, title: title) { return found }
        // A browser that gave no page address (no Apple Events permission, or Firefox): Fallback can't tell
        // where the file went. Each window title is its own unknown place, so labelling one doesn't relabel all.
        if rules.browsers?.contains(appBundleID) == true {
            let window = Self.windowTitle(title ?? "", appName: appName)
            return Destination(key: "window:\(appBundleID):\(window.lowercased())", label: "Unlabelled", source: .fallback)
        }
        return Destination(key: "app:\(appBundleID)", label: appName, source: .fallback)
    }

    /// PRD 16.4 P-1 (extends FR-8): an email's To recipients become the destination.
    /// - All at one company: the company (careers@palmonas.com → Palmonas, key `email:palmonas.com`).
    /// - All personal addresses (gmail.com…): the people themselves, key `email-person:<address>`, labelled with
    ///   the address, so W2 and W3 compare per person instead of lumping everyone into "Gmail".
    /// - Mixed, several companies, or nothing readable: nil (today's behaviour).
    public func resolve(recipients: [String]) -> Destination? {
        let addresses = Array(Set(recipients.compactMap { address -> String? in
            let clean = address.lowercased().trimmingCharacters(in: .whitespaces)
            let parts = clean.split(separator: "@")
            guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].hasSuffix(".") else { return nil }
            return clean
        })).sorted()
        guard !addresses.isEmpty else { return nil }
        let domains = Set(addresses.map { mainDomain(String($0.split(separator: "@")[1])) })
        let personal = Set(rules.personalMailDomains ?? [])
        if domains.isSubset(of: personal) {
            let people = addresses.joined(separator: ", ")
            return Destination(key: "email-person:\(people)", label: people, source: .rule)
        }
        guard domains.count == 1, let main = domains.first else { return nil }
        return Destination(key: "email:\(main)", label: Self.titleCased(String(main.split(separator: ".")[0])), source: .rule)
    }

    /// Who a destination is (PRD 8.5). A destination is a recipient only when Fallback can name who receives
    /// the file: a company or a person. A platform (a form, a file-sharing site, LinkedIn's feed) is neither.
    public enum Kind: Sendable, Equatable {
        /// A company: a careers site, a company website, a company email domain, a Slack channel.
        case company
        /// A person: personal email addresses.
        case person
        /// A platform that passes the file on to someone Fallback can't name.
        case platform
        /// Fallback can't tell: Gmail without a readable To field, a chat app, an unrecognised page.
        case unknown
    }

    public static let platformKeys: Set<String> = ["google-forms", "google-drive", "dropbox", "wetransfer", "typeform", "linkedin"]
    static let serviceKeys: Set<String> = ["gmail", "outlook", "whatsapp-web"]

    public static func kind(key: String) -> Kind {
        if key.hasPrefix("email-person:") { return .person }
        if platformKeys.contains(key) { return .platform }
        if serviceKeys.contains(key) || key.hasPrefix("app:") || isUnknown(key: key) { return .unknown }
        return .company
    }

    /// A window's title without the browser's name and profile: "Upload - Google Chrome – Anshu" → "Upload".
    public static func windowTitle(_ title: String, appName: String) -> String {
        let pattern = #"\s[-–—]\s(Google Chrome|Chrome|Safari|Mozilla Firefox|Firefox|Brave|Microsoft Edge|Edge|Arc|Vivaldi)\b.*$"#
        let trimmed = title.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return String(trimmed.prefix(80))
    }

    /// True for a destination Fallback couldn't resolve at all (FR-37). Not for apps like Mail or Slack,
    /// where the app itself is the destination (Medium confidence).
    public static func isUnknown(key: String) -> Bool { key.hasPrefix("window:") }

    private func web(host: String, path: String, title: String) -> Destination? {
        for rule in rules.web {
            guard let hostMatch = Self.match(rule.host, host) else { continue }
            var label = hostMatch
            if let pathRegex = rule.path {
                guard let pathMatch = Self.match(pathRegex, path) else { continue }
                label = label ?? pathMatch
            }
            if let titleRegex = rule.title { label = label ?? Self.match(titleRegex, title) ?? nil }
            if let captured = label, !captured.isEmpty {
                let pretty = rule.titleCase == true ? Self.titleCased(captured) : captured
                return Destination(key: "\(rule.id):\(captured.lowercased())", label: pretty, source: .rule)
            }
            if let fixed = rule.fixed ?? rule.fallback {
                return Destination(key: rule.id, label: fixed, source: .rule)
            }
        }
        return nil
    }

    private func app(bundleID: String, title: String) -> Destination? {
        for rule in rules.apps where rule.bundleIDs.contains(bundleID) {
            guard let captured = Self.match(rule.title, title) ?? nil else { continue }
            let label = (rule.labelPrefix ?? "") + captured
            let scope = Self.capture(rule.title, title, group: "scope").map { "\($0.lowercased())/" } ?? ""
            return Destination(key: "\(rule.id):\(scope)\(label.lowercased())", label: label, source: .rule)
        }
        return nil
    }

    /// Main domain: careers.acme.co.in → acme.co.in.
    // shortcut: a short list of multi-part suffixes, not the full Public Suffix List; switch to the full list if a real site resolves wrongly.
    private func domain(_ host: String) -> Destination {
        let main = mainDomain(host)
        return Destination(key: "domain:\(main)", label: main, source: .fallback)
    }

    private func mainDomain(_ host: String) -> String {
        let parts = host.split(separator: ".").map(String.init)
        let lastTwo = parts.suffix(2).joined(separator: ".")
        let keep = rules.multiPartSuffixes.contains(lastTwo) ? 3 : 2
        return parts.suffix(keep).joined(separator: ".")
    }

    /// nil when the regex doesn't match; .some(nil) when it matches without a label group.
    private static func match(_ pattern: String, _ text: String) -> String?? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        guard regex.pattern.contains("(?<label>"), let range = Range(result.range(withName: "label"), in: text) else { return .some(nil) }
        return .some(String(text[range]).trimmingCharacters(in: .whitespaces))
    }

    private static func capture(_ pattern: String, _ text: String, group: String) -> String? {
        guard pattern.contains("(?<\(group)>"),
              let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(result.range(withName: group), in: text) else { return nil }
        return String(text[range])
    }

    /// razorpay → Razorpay, acme-corp → Acme Corp.
    private static func titleCased(_ text: String) -> String {
        text.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalized
    }
}
