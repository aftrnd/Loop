import Foundation

/// A topic in the directory the topic function keeps in `topics/{id}`: its look, what it covers and where its news
/// comes from, for Discover and for opening its page without one of its posts.
struct TopicEntry: Identifiable, Hashable {
    let topic: LoopTopic
    let name: String
    /// What it covers, such as "the Pittsburgh Steelers"
    let about: String?
    /// One sentence on its latest news, written by Claude after a run that posts; nil until the first
    let brief: String?
    /// The publishers its stories come from
    let sources: [String]
    /// Its place in the directory
    let order: Int
    /// The part of Discover it's listed in, such as Sports; nil in a directory written before sections
    var section: String? = nil
    /// The id of the league topic a team plays in, under which Discover lists it; nil for every other topic
    var league: String? = nil
    /// A team's division, such as AFC North
    var division: String? = nil
    /// Whether an account that has never chosen what to follow follows it: every topic but most teams
    var followedByDefault = true

    var id: String {
        topic.id
    }

    /// The author id its posts are written under
    var authorId: String {
        "topic_\(topic.id)"
    }
}

/// A part of Discover: a section's topics, or a league's teams in one division.
struct TopicGroup: Identifiable {
    /// Its header, or nil for topics from a directory written before sections, listed without one
    let title: String?
    let entries: [TopicEntry]

    var id: String {
        title ?? ""
    }

    /// Discover's sections, in the directory's order of their first topics. Teams are left out: each league lists
    /// its own.
    static func sections(of topics: [TopicEntry]) -> [TopicGroup] {
        grouped(topics.filter { $0.league == nil }, by: \.section)
    }

    /// A league's teams by division, in the directory's order.
    static func divisions(of leagueId: String, in topics: [TopicEntry]) -> [TopicGroup] {
        grouped(topics.filter { $0.league == leagueId }, by: \.division)
    }

    private static func grouped(_ topics: [TopicEntry], by key: KeyPath<TopicEntry, String?>) -> [TopicGroup] {
        var titles: [String?] = []
        var entries: [String?: [TopicEntry]] = [:]
        for entry in topics {
            let title = entry[keyPath: key]
            if entries[title] == nil {
                titles.append(title)
            }
            entries[title, default: []].append(entry)
        }
        return titles.map { TopicGroup(title: $0, entries: entries[$0] ?? []) }
    }
}

/// How a topic's line names the publishers its posts summarize, after the AI mark.
enum TopicSources {
    /// The sources, longest first: up to two by name and how many more, then one by name, then only how many
    static func variants(_ sources: [String]) -> [String] {
        switch sources.count {
        case 0: return ["News summaries"]
        case 1: return [sources[0]]
        case 2: return ["\(sources[0]) and \(sources[1])", "\(sources[0]) and 1 more", "2 sources"]
        default:
            return [
                "\(sources[0]), \(sources[1]) and \(sources.count - 2) more",
                "\(sources[0]) and \(sources.count - 1) more",
                "\(sources.count) sources"
            ]
        }
    }

    static func spokenText(_ sources: [String]) -> String {
        guard !sources.isEmpty else { return "News summaries written by AI" }
        return "Summaries written by AI, from " + ListFormatter.localizedString(byJoining: sources)
    }
}
