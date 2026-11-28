import Foundation

/// What the Share screen keeps for a clip: the caption, the sites and the links choice.
/// It is saved with the clip, so the screen opens again as you left it.
struct ShareDraft: Codable, Equatable, Sendable {
    var caption = ""
    var sites: [SocialSite] = SocialSite.defaultSelection
    /// Adds the links post (the streaming links) after the caption. It is off for a new post
    /// (#166): the person checks it to add the links.
    var addLinks = false

    /// The text of a post in the browser: the caption, then the links post when `addLinks` is on.
    /// A direct post (`ClipThread`) puts the links in a reply instead.
    func text(linksPost: String?) -> String {
        let caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard addLinks, let links = linksPost?.trimmingCharacters(in: .whitespacesAndNewlines), !links.isEmpty else {
            return caption
        }
        return caption.isEmpty ? links : caption + "\n\n" + links
    }

    var json: String? {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) }
    }

    init(caption: String = "", sites: [SocialSite] = SocialSite.defaultSelection, addLinks: Bool = false) {
        self.caption = caption
        self.sites = sites
        self.addLinks = addLinks
    }

    /// The saved draft of the clip, else a new draft with the sites checked last.
    init(json: String?, defaults: UserDefaults = .standard) {
        if let data = json?.data(using: .utf8), let saved = try? JSONDecoder().decode(ShareDraft.self, from: data) {
            self = saved
        } else {
            self.init(sites: ShareDefaults.sites(in: defaults))
        }
    }

    enum CodingKeys: String, CodingKey { case caption, sites, addLinks }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        caption = try c.decodeIfPresent(String.self, forKey: .caption) ?? ""
        // A site that a later version removes is left out, not an error.
        let raw = try c.decodeIfPresent([String].self, forKey: .sites) ?? []
        sites = raw.compactMap(SocialSite.init(rawValue:))
        addLinks = try c.decodeIfPresent(Bool.self, forKey: .addLinks) ?? false
    }
}

/// The sites checked last. They are the default for the next clip.
enum ShareDefaults {
    static let key = "shareSites"

    static func sites(in defaults: UserDefaults = .standard) -> [SocialSite] {
        guard let keys = defaults.stringArray(forKey: key) else { return SocialSite.defaultSelection }
        return keys.compactMap(SocialSite.init(rawValue:))
    }

    static func set(_ sites: [SocialSite], in defaults: UserDefaults = .standard) {
        defaults.set(SocialSite.allCases.filter(sites.contains).map(\.rawValue), forKey: key)
    }
}
