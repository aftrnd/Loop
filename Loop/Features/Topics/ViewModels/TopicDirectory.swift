import Foundation
import FirebaseAuth
import os

/// The topics in the directory and the ones you follow, shared by Discover, topic pages and Home, so a follow made in
/// one shows in the others at once.
///
/// What you follow is `followedTopics` on your own profile. An account that has never chosen has no list and follows
/// the topics the directory marks as followed by default (every topic but most teams), new ones included; its first
/// change saves those topics with that one added or taken out.
@MainActor
@Observable
final class TopicDirectory {
    static let shared = TopicDirectory()

    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    enum FollowsState {
        case unread
        case read
        /// The read failed; you're shown following every topic, and a change reads them again before it saves
        case failed
    }

    /// Every topic, in the directory's order
    private(set) var topics: [TopicEntry] = [] {
        didSet { looks = Dictionary(topics.map { ($0.id, $0.topic) }, uniquingKeysWith: { first, _ in first }) }
    }
    /// Each listed topic as the directory draws it now, by id
    private var looks: [String: LoopTopic] = [:]
    private(set) var state: LoadState = .idle
    private(set) var followsState: FollowsState = .unread
    /// The topics you follow, or nil when you haven't chosen or they couldn't be read
    private(set) var followedIds: Set<String>?
    /// The photo of each topic's latest story that has one, by id, read as Discover shows the topic
    private(set) var storyPhotos: [String: URL] = [:]

    private let logger = Logger(subsystem: "com.nejack.Loop", category: "TopicDirectory")
    /// The account the follows were read for
    @ObservationIgnored private var userId: String?
    @ObservationIgnored private var directoryTask: Task<Void, Never>?
    @ObservationIgnored private var followsTask: Task<Void, Never>?
    /// The topics whose story photo has been read, or is being read, this session
    @ObservationIgnored private var storyPhotoReads: Set<String> = []
    /// How many of a topic's latest posts are searched for a photo
    private static let storyPhotoSearch = 6

    private init() {}

    /// A topic as the directory draws it now. A post keeps the look its topic had when it was written, so a new color or
    /// mark reaches older posts through here. The topic as given until the directory is read, or if it isn't listed.
    func current(_ topic: LoopTopic) -> LoopTopic {
        looks[topic.id] ?? topic
    }

    /// Whether you follow a topic: by your list, or until you choose by the directory's default. Nil until that is
    /// known; a topic the directory doesn't list, or every topic when it can't be read, counts as followed.
    func isFollowing(_ topicId: String) -> Bool? {
        guard followsState != .unread else { return nil }
        if let followedIds {
            return followedIds.contains(topicId)
        }
        if let entry = topics.first(where: { $0.id == topicId }) {
            return entry.followedByDefault
        }
        return state == .loaded || !topics.isEmpty || isDirectoryFailed ? true : nil
    }

    /// The topics whose posts Home shows: the ones you follow, or nil for every topic, when that isn't known: you
    /// haven't chosen and the directory hasn't been read.
    var shownTopicIds: Set<String>? {
        if let followedIds {
            return followedIds
        }
        guard !topics.isEmpty else { return nil }
        return defaultIds
    }

    /// The topics an account that has never chosen follows
    private var defaultIds: Set<String> {
        Set(topics.filter(\.followedByDefault).map(\.id))
    }

    private var isDirectoryFailed: Bool {
        if case .failed = state { true } else { false }
    }

    // MARK: - Loading

    /// Reads the directory once, or again after a failure or with `refresh`, for the latest briefs.
    func loadDirectory(refresh: Bool = false) async {
        guard refresh || state != .loaded else { return }
        if directoryTask == nil {
            directoryTask = Task { await readDirectory() }
        }
        await directoryTask?.value
        directoryTask = nil
    }

    private func readDirectory() async {
        if topics.isEmpty {
            state = .loading
        }
        do {
            let read = try await FirebaseService.shared.topicDirectory()
            if read != topics {
                topics = read
            }
            state = .loaded
        } catch {
            logger.error("Topic directory read failed: \(error.localizedDescription, privacy: .public)")
            // A refresh that fails keeps the topics already listed
            if topics.isEmpty {
                state = .failed("Check your connection and try again.")
            }
        }
    }

    /// Reads the topics you follow once for each account, and the directory too if you haven't chosen, whose defaults
    /// you then follow. Returns `shownTopicIds`.
    @discardableResult
    func follows() async -> Set<String>? {
        resetIfAccountChanged()
        if followsState != .read {
            if followsTask == nil {
                followsTask = Task { await readFollows() }
            }
            await followsTask?.value
            followsTask = nil
        }
        if followedIds == nil {
            await loadDirectory()
        }
        return shownTopicIds
    }

    private func readFollows() async {
        let readFor = userId
        do {
            let ids = try await FirebaseService.shared.followedTopics()
            guard readFor == userId else { return }
            followedIds = ids
            followsState = .read
        } catch {
            logger.error("Followed topics read failed: \(error.localizedDescription, privacy: .public)")
            guard readFor == userId else { return }
            followsState = .failed
        }
    }

    /// Forgets the last account's follows when someone else has signed in.
    private func resetIfAccountChanged() {
        let currentUserId = Auth.auth().currentUser?.uid
        guard currentUserId != userId else { return }
        userId = currentUserId
        followedIds = nil
        followsState = .unread
    }

    /// Reads the photo of a topic's latest story once a session; a failed read is tried again the next time.
    func loadStoryPhoto(for entry: TopicEntry) async {
        guard storyPhotoReads.insert(entry.id).inserted else { return }
        do {
            let posts = try await FirebaseService.shared.getUserLoops(
                userId: entry.authorId,
                limit: Self.storyPhotoSearch
            )
            if let url = posts.lazy.compactMap({ $0.link?.imageURL.flatMap(URL.init(string:)) }).first {
                storyPhotos[entry.id] = url
            }
        } catch {
            storyPhotoReads.remove(entry.id)
            logger.error(
                "Story photo read failed for \(entry.id, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    // MARK: - Following

    /// Follows or unfollows a topic at once, then saves it; if the save fails, it changes back and throws.
    func setFollowing(_ following: Bool, topicId: String) async throws {
        await follows()
        guard followsState == .read else { throw TopicDirectoryError.followsUnread }

        let base: Set<String>
        if let followedIds {
            base = followedIds
        } else {
            // The first choice: the topics followed by default, with this one added or taken out
            guard state == .loaded, !topics.isEmpty else { throw TopicDirectoryError.directoryUnread }
            base = defaultIds
        }

        var updated = base
        if following {
            updated.insert(topicId)
        } else {
            updated.remove(topicId)
        }
        let previous = followedIds
        guard updated != previous else { return }

        followedIds = updated
        do {
            try await FirebaseService.shared.setFollowedTopics(updated)
        } catch {
            // Unless a later change has replaced it meanwhile
            if followedIds == updated {
                followedIds = previous
            }
            throw error
        }
    }
}

enum TopicDirectoryError: LocalizedError {
    case followsUnread
    case directoryUnread

    var errorDescription: String? {
        switch self {
        case .followsUnread: "The topics you follow couldn't be read."
        case .directoryUnread: "The list of topics couldn't be read."
        }
    }
}
