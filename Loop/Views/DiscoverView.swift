import SwiftUI
import os

/// Every topic Loop writes news posts for, by section. A section of leagues, such as Sports, is a shelf of cards you
/// slide through, each in its league's color with Follow in its corner, and a row under it opens a league's teams. The
/// other sections are laid out as topic posts begin: the header with Follow beside it and the topic's brief under it.
/// Pulling the page down shows a search field, and searching shows the topics and teams that match as icons. Home shows
/// the posts of the topics you follow; a topic opens its page.
struct DiscoverView: View {
    @Environment(SheetRouter.self) private var sheetRouter
    private let directory = TopicDirectory.shared

    /// The league whose teams are open, pushed on Discover's stack
    @State private var path: [DiscoverTeams] = []
    /// What Discover's search field holds, and whether it is in use
    @State private var query = ""
    @State private var isSearching = false
    /// What the teams page's search field holds
    @State private var teamQuery = ""
    /// How wide an icon grid's rows are, which decides how many icons fit in one
    @State private var iconGridWidth: CGFloat = 0

    /// Topics whose follow is saving; their buttons ignore taps until it has
    @State private var savingIds: Set<String> = []
    /// A new value for a topic plays the follow sparkle on its button once
    @State private var sparkleBursts: [String: UUID] = [:]
    /// A failed follow, shown in an alert
    @State private var actionError: String?

    private static let logger = Logger(subsystem: "com.nejack.Loop", category: "DiscoverView")

    var body: some View {
        NavigationStack(path: $path) {
            content
                .discoverPage(title: "Discover")
                .navigationDestination(for: DiscoverTeams.self) { teams in
                    let found = directory.topics.filter { matches($0, teamQuery) }
                    iconGrid(
                        TopicGroup.divisions(of: teams.league.id, in: found),
                        query: teamQuery,
                        league: teamQuery.isEmpty ? teams.league : nil
                    )
                        .searchable(
                            text: $teamQuery,
                            placement: .navigationBarDrawer(displayMode: .automatic),
                            prompt: "Search teams"
                        )
                        .discoverPage(title: "\(teams.league.name) teams")
                        .onDisappear {
                            teamQuery = ""
                        }
                }
        }
        .task {
            async let directoryLoad: Void = directory.loadDirectory()
            async let followsLoad = directory.follows()
            _ = await (directoryLoad, followsLoad)
        }
        .alert("Error", isPresented: errorAlertBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { actionError != nil },
            set: { isPresented in
                if !isPresented {
                    actionError = nil
                }
            }
        )
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if !directory.topics.isEmpty {
            Group {
                if isSearching || !query.isEmpty {
                    iconGrid(searchGroups, query: query)
                } else {
                    topicList(TopicGroup.sections(of: directory.topics))
                }
            }
            // Out of sight until the page is pulled down
            .searchable(
                text: $query,
                isPresented: $isSearching,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: "Search topics and teams"
            )
        } else {
            switch directory.state {
            case .idle, .loading:
                ProgressView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("Topics didn't load", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") {
                        Task {
                            await directory.loadDirectory()
                        }
                    }
                }
            case .loaded:
                ContentUnavailableView(
                    "No topics yet",
                    systemImage: "square.grid.2x2",
                    description: Text("Topics show here once they post their first news.")
                )
            }
        }
    }

    /// The sections, a section of leagues as a shelf and the rest as rows
    private func topicList(_ sections: [TopicGroup]) -> some View {
        FeedListView(
            onRefresh: {
                // For the latest briefs
                await directory.loadDirectory(refresh: true)
            }
        ) {
            let firstId = sections.first?.id
            let lastId = sections.last?.id

            ForEach(sections) { section in
                if section.entries.contains(where: hasTeams) {
                    leagueShelf(section, isFirst: section.id == firstId, isLast: section.id == lastId)
                } else {
                    topicRows(section, isFirst: section.id == firstId, isLast: section.id == lastId)
                }
            }
        }
    }

    private func hasTeams(_ league: TopicEntry) -> Bool {
        directory.topics.contains { $0.league == league.id }
    }

    private func isFollowing(_ entry: TopicEntry) -> Bool {
        directory.isFollowing(entry.id) ?? false
    }

    // MARK: - Leagues

    /// A section of leagues: its title, its leagues as cards in a row that slides, two and a half in view, and under
    /// them a row for each league's teams. The cards start in line with the title and the teams' tiles.
    private func leagueShelf(_ section: TopicGroup, isFirst: Bool, isLast: Bool) -> some View {
        let gap = CardLayoutConstants.horizontalPadding
        return BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
            // Two parts below the section above, as a title is in the rows
            if !isFirst {
                Color.clear.frame(height: 0)
            }
            if let title = section.title {
                DiscoverGroupTitle(title: title)
                    .padding(.horizontal, gap)
            }

            ScrollView(.horizontal) {
                LazyHStack(spacing: gap) {
                    ForEach(section.entries) { league in
                        DiscoverLeagueCard(entry: league, photo: directory.storyPhotos[league.id]) {
                            sheetRouter.showTopic(TopicPage(entry: league))
                        } follow: {
                            followCircle(for: league)
                        }
                        .containerRelativeFrame(.horizontal, count: 5, span: 2, spacing: gap)
                        .task {
                            await directory.loadStoryPhoto(for: league)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, CardLayoutConstants.avatarSpacing, for: .scrollContent)
            .scrollIndicators(.hidden)
            .alignmentGuide(.visibleTop) { $0[.top] }
            .alignmentGuide(.visibleBottom) { $0[.bottom] }

            ForEach(section.entries.filter(hasTeams)) { league in
                DiscoverTeamsRow(
                    league: league,
                    teams: directory.topics.filter { $0.league == league.id },
                    isFollowing: isFollowing
                ) {
                    path.append(DiscoverTeams(league: league))
                }
                .padding(.horizontal, gap)
            }

            if !isLast {
                Color.clear.frame(height: 0)
            }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        // The shelf runs to the screen's edges
        .listRowInsets(EdgeInsets())
    }

    /// Follow on a league's card: a glass circle in the card's corner over its photo, tinted the league's ink to follow
    /// and plain glass once you do, as Follow and Following are on the rows
    private func followCircle(for entry: TopicEntry) -> some View {
        let isFollowing = isFollowing(entry)
        let tile = Color(hex: entry.topic.color) ?? Color(.systemGray5)
        let ink = Color(hex: entry.topic.ink) ?? .white
        return Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Task {
                await toggleFollow(entry)
            }
        } label: {
            // Follow's symbol, in a square as tall as its label's text
            Image(systemName: isFollowing ? "checkmark" : "plus")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isFollowing ? ink : tile)
                .opacity(savingIds.contains(entry.id) ? 0.5 : 1)
                .frame(width: 16, height: 16)
        }
        .buttonBorderShape(.circle)
        .modifier(ProfileActionGlass(isProminent: !isFollowing))
        .tint(ink)
        .opacity(directory.isFollowing(entry.id) == nil ? 0 : 1)
        .overlay {
            sparkle(for: entry)
        }
        .accessibilityLabel(isFollowing ? "Following \(entry.name)" : "Follow \(entry.name)")
    }

    // MARK: - Rows

    /// A section's topics as rows, spaced as Home's posts are: a divider a part spacing below where a topic visibly
    /// ends, the next topic as far below it. The section's title takes the divider's place: it starts two parts below
    /// the section above, and its topics a part below it.
    @ViewBuilder
    private func topicRows(_ section: TopicGroup, isFirst isFirstSection: Bool, isLast isLastSection: Bool) -> some View {
        let firstId = section.entries.first?.id
        let lastId = section.entries.last?.id

        ForEach(section.entries) { entry in
            let isFirst = entry.id == firstId
            let isLast = entry.id == lastId

            BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
                if isFirst, let title = section.title {
                    if !isFirstSection {
                        Color.clear.frame(height: 0)
                    }
                    DiscoverGroupTitle(title: title)
                }

                DiscoverTopicRow(entry: entry) {
                    sheetRouter.showTopic(TopicPage(entry: entry))
                } follow: {
                    followButton(for: entry)
                }
                .padding(.top, isFirst ? 0 : CardLayoutConstants.partSpacing - CardLayoutConstants.topPadding)

                if !isLast {
                    PostDivider()
                } else if !isLastSection {
                    // Ends a part below the section's last topic, where the next title's gap begins
                    Color.clear.frame(height: 0)
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
        }
    }

    // MARK: - Icons

    /// Topics as icons under their group's name: what a search finds, and a league's teams. The device decides the
    /// grid: as many columns as an avatar and the gap beside it fit across the posts' margins, each icon centered in an
    /// equal share of the row, and a short row centered under the full ones. A group's name sits centered in a divider,
    /// two parts below the group above, and its icons a part below it. A league's teams start under the league's card.
    private func iconGrid(_ groups: [TopicGroup], query: String, league: TopicEntry? = nil) -> some View {
        let measured = iconGridWidth > 0
        let columns = measured ? max(1, Int(iconGridWidth / Self.iconCell)) : 4
        let cell: CGFloat? = measured ? iconGridWidth / CGFloat(columns) : nil
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let league {
                    DiscoverLeagueCard(entry: league, photo: directory.storyPhotos[league.id], photoAspect: 5 / 2) {
                        sheetRouter.showTopic(TopicPage(entry: league))
                    } follow: {
                        followCircle(for: league)
                    }
                    .task {
                        await directory.loadStoryPhoto(for: league)
                    }
                }

                ForEach(groups) { group in
                    BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
                        if group.id != groups.first?.id || league != nil {
                            Color.clear.frame(height: 0)
                        }
                        if let title = group.title {
                            DiscoverGroupDivider(title: title)
                        }

                        let rows = stride(from: 0, to: group.entries.count, by: columns).map {
                            Array(group.entries[$0..<min($0 + columns, group.entries.count)])
                        }
                        ForEach(rows, id: \.[0].id) { row in
                            HStack(alignment: .top, spacing: 0) {
                                ForEach(row) { entry in
                                    DiscoverIcon(entry: entry, isFollowing: isFollowing(entry)) {
                                        sheetRouter.showTopic(TopicPage(entry: entry))
                                    }
                                    .frame(width: cell)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                iconGridWidth = width
            }
            .padding(.horizontal, CardLayoutConstants.avatarSpacing)
            .padding(.vertical, CardLayoutConstants.topPadding)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if groups.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    /// The least room an icon takes in a row: its avatar and the gap the feed leaves beside one
    private static let iconCell = CardLayoutConstants.avatarSize + CardLayoutConstants.avatarSpacing

    /// The topics a search finds, in Discover's sections, each league's teams after the section by division
    private var searchGroups: [TopicGroup] {
        let found = directory.topics.filter { matches($0, query) }
        return TopicGroup.sections(of: directory.topics).flatMap { section in
            [TopicGroup(title: section.title, entries: section.entries.filter { matches($0, query) })]
                + section.entries.flatMap { TopicGroup.divisions(of: $0.id, in: found) }
        }
        .filter { !$0.entries.isEmpty }
    }

    /// Whether the search is empty or a topic's name, what it covers, its league, division or section holds it
    private func matches(_ entry: TopicEntry, _ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        return [entry.name, entry.about, entry.league, entry.division, entry.section].contains {
            $0?.localizedStandardContains(query) == true
        }
    }

    // MARK: - Follow

    /// Follow in glass tinted ink, Following in plain glass, as on a profile's page. Its label shows once whether you
    /// follow the topic is known, so it never flips from Follow to Following as the list appears.
    private func followButton(for entry: TopicEntry) -> some View {
        let isFollowing = isFollowing(entry)
        return Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Task {
                await toggleFollow(entry)
            }
        } label: {
            // As wide as Following either way, so the text beside it never moves
            ZStack {
                ProfileActionLabel(symbol: "checkmark", title: "Following", isLoading: false)
                    .hidden()
                ProfileActionLabel(
                    symbol: isFollowing ? "checkmark" : "plus",
                    title: isFollowing ? "Following" : "Follow",
                    isLoading: savingIds.contains(entry.id)
                )
            }
            .fixedSize()
            // Following is plain glass, so its label is in the type's color rather than the page's. The page's color
            // is the system background color, as on the composer's Post: the background style resolves to white on
            // the ink glass in dark mode
            .foregroundStyle(isFollowing ? Color.primary : Color(.systemBackground))
        }
        // Not disabled while the follow saves, so the glass doesn't dim for the length of the write; toggleFollow
        // ignores taps until it finishes
        .modifier(ProfileActionGlass(isProminent: !isFollowing))
        .tint(.primary)
        .opacity(directory.isFollowing(entry.id) == nil ? 0 : 1)
        .overlay {
            sparkle(for: entry)
        }
        .accessibilityLabel(isFollowing ? "Following \(entry.name)" : "Follow \(entry.name)")
    }

    /// A fresh SparkleAnimation plays once when it appears, so each follow inserts a new one
    @ViewBuilder
    private func sparkle(for entry: TopicEntry) -> some View {
        if let burst = sparkleBursts[entry.id] {
            SparkleAnimation()
                .id(burst)
                .allowsHitTesting(false)
                .task(id: burst) {
                    // The burst runs 0.1s plus 1.5s; remove it once it has faded out
                    try? await Task.sleep(for: .seconds(1.6))
                    if !Task.isCancelled, sparkleBursts[entry.id] == burst {
                        sparkleBursts[entry.id] = nil
                    }
                }
        }
    }

    private func toggleFollow(_ entry: TopicEntry) async {
        guard let wasFollowing = directory.isFollowing(entry.id), !savingIds.contains(entry.id) else { return }

        savingIds.insert(entry.id)
        defer { savingIds.remove(entry.id) }
        if !wasFollowing {
            sparkleBursts[entry.id] = UUID()
        }

        do {
            try await directory.setFollowing(!wasFollowing, topicId: entry.id)
        } catch {
            Self.logger.error("Topic follow change failed: \(error.localizedDescription, privacy: .public)")
            actionError = wasFollowing
                ? "Couldn't unfollow \(entry.name). Please try again."
                : "Couldn't follow \(entry.name). Please try again."
        }
    }
}

// MARK: - Page

/// A league's teams, pushed on Discover's stack
private struct DiscoverTeams: Hashable {
    let league: TopicEntry
}

private extension View {
    /// Discover's pages: the system background, and the title in the toolbar's middle over no bar
    func discoverPage(title: String) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.headline)
                        .fontWeight(.semibold)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// A section's title in line with the topics' avatars, such as Sports.
private struct DiscoverGroupTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.title2)
            .fontWeight(.bold)
            .visibleTopAtCapHeight(of: .title2)
            .padding(.horizontal, CardLayoutConstants.horizontalPadding)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A group's name over its icons, such as AFC North: centered in a divider that runs through its capitals' middle,
/// half a part from either side of it.
private struct DiscoverGroupDivider: View {
    let title: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let capHeight = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).capHeight
        HStack(spacing: CardLayoutConstants.partSpacing / 2) {
            line
            Text(title)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] - capHeight / 2 }
            line
        }
        .visibleTopAtCapHeight(of: .subheadline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isHeader)
    }

    private var line: some View {
        Rectangle()
            .fill(CardLayoutConstants.dividerColor)
            .frame(height: CardLayoutConstants.dividerHeight)
    }
}

// MARK: - League Card

/// A league as a card built from a news card's rules: the photo of its latest story set in the ink frame, its corners
/// concentric with the card's and its edge in the frame's faint rim, and the league's name reversed out of the ink
/// under it, the frame's text inset from the card's leading and bottom edges and a tab's padding under the photo, as a
/// news card sets its headline. Follow's glass circle sits on the photo's top trailing corner, the frame's width in
/// from its edges as the photo is from the card's. Until the photo loads, or for a league with none, the league's color
/// fills its place.
private struct DiscoverLeagueCard<Follow: View>: View {
    let entry: TopicEntry
    let photo: URL?
    /// A news card's photo: 4:3 on the shelf, as a big story's is, and 5:2 across a page, as any other story's is
    var photoAspect: CGFloat = 4 / 3
    let onOpen: () -> Void
    @ViewBuilder let follow: Follow

    var body: some View {
        let color = Color(hex: entry.topic.color) ?? Color(.systemGray5)
        Button(action: onOpen) {
            BaselineSpacedVStack(spacing: InkFrame.photoRadius) {
                color
                    .aspectRatio(photoAspect, contentMode: .fit)
                    .overlay {
                        if let photo {
                            CachedAsyncImage(url: photo, trimsEdges: true, fadeIn: ProfileView.imageFadeIn) { image in
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } placeholder: {
                                color
                            }
                        }
                    }
                    .clipShape(InkFrame.photo)
                    .overlay {
                        InkFrame.photoRim
                    }

                Text(entry.name)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, InkFrame.photoRadius)
                    .visibleTopAtCapHeight(of: .subheadline)

                // The name's baseline a tab's padding above the frame's inner edge
                Color.clear
                    .frame(height: 0)
            }
            .inkFramed()
            .contentShape(InkFrame.card)
        }
        .buttonStyle(DiscoverCardButtonStyle())
        .overlay(alignment: .topTrailing) {
            follow
                .padding(InkFrame.width * 2)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Icon

/// A topic as an icon: its avatar, with a check on its corner when you follow it, and its name centered half a part
/// below. The whole icon opens the topic's page.
private struct DiscoverIcon: View {
    let entry: TopicEntry
    let isFollowing: Bool
    let onOpen: () -> Void

    var body: some View {
        let side = CardLayoutConstants.avatarSize
        Button(action: onOpen) {
            BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing / 2) {
                TopicAvatar(topic: entry.topic, size: side)
                    .overlay {
                        if isFollowing {
                            // Centered on the corner's curve, halfway round it
                            let corner = side * AvatarShape.cornerRatio
                            let inset = corner - corner / 2.squareRoot()
                            check
                                .position(x: side - inset, y: inset)
                        }
                    }

                // A long name runs past the avatar's sides, into the gap between icons
                Text(entry.name)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .visibleTopAtCapHeight(of: .caption1)
                    .frame(width: side)
            }
            // As wide as the avatar, so a row's share of the width centers it
            .frame(width: side)
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.94))
        .accessibilityLabel(entry.name)
        .accessibilityValue(isFollowing ? "Following" : "")
    }

    /// A check in a disc, cut out of what's under it by a ring of the page's color
    private var check: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 18, weight: .semibold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(Color(.systemBackground), Color.primary)
            .background {
                Circle()
                    .fill(Color(.systemBackground))
                    .padding(-2)
            }
    }
}

// MARK: - Topic Row

/// A topic as its posts begin: its squircle, name, and the AI mark with its sources, then its brief as a post's text.
/// The whole row opens the topic's page except Follow, which sits beside the header on the avatar's middle.
private struct DiscoverTopicRow<Follow: View>: View {
    let entry: TopicEntry
    let onOpen: () -> Void
    @ViewBuilder let follow: Follow

    var body: some View {
        let sources = TopicSources.variants(entry.sources)
        BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
            HStack(spacing: CardLayoutConstants.avatarSpacing) {
                PostHeader(
                    avatarURL: nil,
                    displayName: entry.name,
                    username: nil,
                    badgeType: nil,
                    topic: entry.topic,
                    source: sources[0],
                    shorterSources: Array(sources.dropFirst())
                )
                .allowsHitTesting(false)

                follow
            }
            // It visibly spans the avatar, which is taller than Follow beside it
            .alignmentGuide(.visibleTop) { $0[.top] }
            .alignmentGuide(.visibleBottom) { $0[.bottom] }

            if let brief = entry.brief, !brief.isEmpty {
                PostContent(text: brief)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, CardLayoutConstants.horizontalPadding)
        .padding(.top, CardLayoutConstants.topPadding)
        .padding(.bottom, CardLayoutConstants.bottomPadding)
        .background {
            // Behind the row, so Follow on top keeps its own taps
            Button(action: onOpen) {
                Color.clear
            }
            .buttonStyle(DiscoverRowButtonStyle())
            .accessibilityLabel("Open \(entry.name)")
        }
    }
}

// MARK: - Teams Row

/// The row that opens a league's teams, laid out as a post's header: the teams' tiles four to a square in the
/// avatar's place, then what it holds and the teams you follow, and a chevron where Follow would be.
private struct DiscoverTeamsRow: View {
    let league: TopicEntry
    let teams: [TopicEntry]
    let isFollowing: (TopicEntry) -> Bool
    let onOpen: () -> Void

    private var followed: [TopicEntry] {
        teams.filter(isFollowing)
    }

    /// The teams you follow, else how many there are
    private var line: String {
        let followed = followed
        switch followed.count {
        case 0: return "All \(teams.count), by division"
        case 1: return "Following \(followed[0].name)"
        case 2: return "Following \(followed[0].name) and \(followed[1].name)"
        default: return "Following \(followed[0].name) and \(followed.count - 1) more"
        }
    }

    var body: some View {
        // The ones you follow first
        let shown = followed + teams.filter { !isFollowing($0) }
        HStack(spacing: CardLayoutConstants.avatarSpacing) {
            TopicTileSquare(topics: shown.prefix(4).map(\.topic), side: CardLayoutConstants.avatarSize)

            VStack(alignment: .leading, spacing: 4) {
                Text("\(league.name) teams")
                    .font(.headline)
                    .fontWeight(.semibold)
                Text(line)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(.tertiary)
        }
        // It visibly spans the tiles, which are taller than the text beside them
        .alignmentGuide(.visibleTop) { $0[.top] }
        .alignmentGuide(.visibleBottom) { $0[.bottom] }
        .padding(.horizontal, CardLayoutConstants.horizontalPadding)
        .padding(.top, CardLayoutConstants.topPadding)
        .padding(.bottom, CardLayoutConstants.bottomPadding)
        .background {
            Button(action: onOpen) {
                Color.clear
            }
            .buttonStyle(DiscoverRowButtonStyle())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(league.name) teams")
        .accessibilityValue(line)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            onOpen()
        }
    }
}

/// Up to four topics' tiles in a square, two by two, as a folder shows its apps.
private struct TopicTileSquare: View {
    let topics: [LoopTopic]
    let side: CGFloat

    /// The gap between tiles: the post header's between its two lines
    private let gap: CGFloat = 4

    var body: some View {
        let tile = (side - gap) / 2
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            ForEach(0..<2, id: \.self) { row in
                GridRow {
                    ForEach(0..<2, id: \.self) { column in
                        let index = row * 2 + column
                        if index < topics.count {
                            TopicAvatar(topic: topics[index], size: tile)
                        } else {
                            AvatarShape()
                                .fill(Color(.systemGray5))
                                .frame(width: tile, height: tile)
                        }
                    }
                }
            }
        }
        .frame(width: side, height: side)
    }
}

// MARK: - Button Styles

/// A league's card, darkened while it is held. Follow sits over the card rather than in it, so it stays as it is.
private struct DiscoverCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                InkFrame.card
                    .fill(.black.opacity(configuration.isPressed ? 0.15 : 0))
            }
            .animation(.easeOut(duration: configuration.isPressed ? 0.1 : 0.3), value: configuration.isPressed)
    }
}

/// The row's press: the card a post sits on, lit while it is held.
private struct DiscoverRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RoundedRectangle(cornerRadius: CardLayoutConstants.cornerRadius)
            .fill(Color(.systemGray6))
            .opacity(configuration.isPressed ? 1 : 0)
            .animation(.easeOut(duration: configuration.isPressed ? 0.1 : 0.3), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

#Preview {
    DiscoverView()
        .environment(SheetRouter())
}
