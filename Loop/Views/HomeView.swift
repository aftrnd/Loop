import SwiftUI

/// HomeView: Home feed using modular component architecture
/// Built with atomic components (PostHeader, PostContent, PostActions) + composite (PostCard)
struct HomeView: View {
    @State private var viewModel = HomeFeedViewModel()
    /// Pulls to refresh so far; each one rolls the glass across the wordmark
    @State private var refreshes = 0
    @Environment(SheetRouter.self) private var sheetRouter
    @Environment(\.scenePhase) private var scenePhase
    private let topicDirectory = TopicDirectory.shared
    
    // Debug settings
    @AppStorage("showLayoutDebugOverlays") private var showLayoutDebugOverlays = false
    @AppStorage("showDebugOverlayButton") private var showDebugOverlayButton = false
    
    var body: some View {
        NavigationStack {
            feedContent
                .background(Color(.systemBackground))
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: {
                            let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                            impactFeedback.impactOccurred()
                            sheetRouter.showCompose { try await viewModel.postLoop($0) }
                        }) {
                            Image(systemName: "plus")
                                .font(.body)
                                .fontWeight(.medium)
                        }
                        .buttonStyle(.plain)
                    }
                    
                    ToolbarItem(placement: .principal) {
                        LoopWordmark(glassSweeps: refreshes)
                    }
                    
                    if showDebugOverlayButton {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(action: {
                                showLayoutDebugOverlays.toggle()
                            }) {
                                Image(systemName: showLayoutDebugOverlays ? "eye.fill" : "eye.slash.fill")
                                    .font(.body)
                                    .fontWeight(.medium)
                                    .foregroundColor(showLayoutDebugOverlays ? .orange : .secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Toggle layout debug overlays")
                        }
                    }
                }
                .toolbarBackground(.automatic, for: .navigationBar)
        }
        .task {
            viewModel.start()
        }
        // Following topics, on their pages or in Discover, changes which posts Home shows
        .onChange(of: topicDirectory.followedIds) { _, followed in
            viewModel.topicFollowsChanged(to: followed)
        }
        .onAppear {
            Task {
                await viewModel.feedDidAppear()
            }
        }
        // Coming back after a while ranks the feed again for the new visit
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                viewModel.appDidEnterBackground()
            case .active:
                Task {
                    await viewModel.appDidBecomeActive()
                }
            default:
                break
            }
        }
        .alert("Error", isPresented: errorAlertBinding) {
            Button("OK") {
                viewModel.clearError()
            }
        } message: {
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
            }
        }
    }
    
    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.clearError()
                }
            }
        )
    }
    
    // MARK: - Feed Content
    
    private var feedContent: some View {
        FeedListView(
            onRefresh: {
                refreshes += 1
                await viewModel.refreshFeed()
            }
        ) {
            if viewModel.isLoading && viewModel.loops.isEmpty {
                loadingView
            } else if viewModel.loops.isEmpty {
                emptyStateView
            } else {
                postsSection
            }
        }
        // A new visit's ranking starts the list back at the top
        .id(viewModel.visitID)
    }
    
    // MARK: - Posts Section
    
    @ViewBuilder
    private var postsSection: some View {
        let firstLoopId = viewModel.loops.first?.id
        let lastLoopId = viewModel.loops.last?.id
        let caughtUp = viewModel.caughtUpPlacement
        
        if caughtUp == .top {
            caughtUpAtTop
        }
        
        ForEach(viewModel.loops) { loop in
            let replies = viewModel.replyPreviews[loop.id]
            // The first post starts the list unless the caught-up line comes before it
            let isFirst = loop.id == firstLoopId && caughtUp != .top
            let isLast = loop.id == lastLoopId
            
            // The divider sits a part spacing below where the post visibly ends, and the next avatar as far below it
            BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
                // Single PostCard handles both cases
                PostCard(
                    loop: loop,
                    isLiked: viewModel.isLikedByCurrentUser(loop),
                    onLike: {
                        Task {
                            await viewModel.toggleLike(for: loop)
                        }
                    },
                    onComment: {
                        if loop.replyCount > 0 {
                            showThread(loop)
                        } else {
                            sheetRouter.showCompose(LoopDraft(replyingTo: loop.id)) { try await viewModel.postLoop($0) }
                        }
                    },
                    onShare: {
                        // TODO: Implement share
                    },
                    onDelete: viewModel.canDeleteLoop(loop) ? {
                        Task {
                            await viewModel.deleteLoop(loop)
                        }
                    } : nil,
                    onAvatarTap: {
                        sheetRouter.showAuthor(of: loop)
                    },
                    replyPreviews: replies,
                    onReplyPreviewTap: {
                        showThread(loop)
                    },
                    onReplyDelete: { reply in
                        Task {
                            await viewModel.deleteLoop(reply)
                        }
                    },
                    canDeleteReply: { reply in
                        viewModel.canDeleteLoop(reply)
                    },
                    isReplyLiked: { reply in
                        viewModel.isLikedByCurrentUser(reply)
                    },
                    showDebugOverlays: showLayoutDebugOverlays
                )
                .padding(.top, isFirst ? 0 : CardLayoutConstants.partSpacing - CardLayoutConstants.topPadding)
                
                // Divider between posts
                if !isLast {
                    PostDivider()
                }
                
                // The last new post: what you've seen before follows, under its own divider
                if caughtUp == .after(loop.id) {
                    CaughtUpMarker(isAtTop: false)
                    PostDivider()
                }
            }
            // Like bursts fly out of the post and land on its divider
            .likeBurstLayer()
            // Seen after a second at least half on screen; the feed ranks posts you haven't seen first
            .onScrollVisibilityChange(threshold: 0.5) { isVisible in
                viewModel.postVisibilityChanged(loop.id, isVisible: isVisible)
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
            .onAppear {
                // Load more content when near the end
                if isLast {
                    Task {
                        await viewModel.loadMoreContent()
                    }
                }
            }
        }
        
        // Loading more indicator
        if viewModel.isLoadingMore {
            HStack {
                Spacer()
                ProgressView()
                    .padding()
                Spacer()
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }
    
    /// Nothing is new this visit: the line leads the feed, its capitals where the first post's avatar would start.
    private var caughtUpAtTop: some View {
        BaselineSpacedVStack(spacing: CardLayoutConstants.topPadding) {
            Color.clear
                .frame(height: 0)
            BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
                CaughtUpMarker(isAtTop: true)
                PostDivider()
            }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
    }
    
    private func showThread(_ loop: Loop) {
        sheetRouter.showThread(loop) {
            Task {
                await viewModel.refreshReplyPreviewForLoop(loop.id)
            }
        }
    }
    
    // MARK: - Loading View
    
    private var loadingView: some View {
        GeometryReader { geometry in
            VStack {
                Spacer()
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.2)
                    Text("Getting your Loops...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(height: 600)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
    
    // MARK: - Empty State View
    
    private var emptyStateView: some View {
        HStack {
            Spacer()
            VStack(spacing: 20) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 60))
                    .foregroundColor(.secondary)
                
                VStack(spacing: 8) {
                    Text("Welcome to Loop!")
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    Text("Start following people to see their loops in your feed, or create your first loop!")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
            }
            .padding(.vertical, 60)
            Spacer()
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

// MARK: - Caught Up

/// Where the posts new since your last visit end and the ones you've seen begin, set as a post header's name and
/// handle, centered: a check where a verified badge sits before a name, then a line under it. The check draws itself
/// in the first time the line comes into view.
private struct CaughtUpMarker: View {
    /// Nothing was new this visit, so the line leads the feed
    let isAtTop: Bool

    @State private var isCheckDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let capHeight = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits).capHeight
        // The header's 4pt between the name's line and the handle's
        VStack(spacing: 4) {
            // On the title's baseline, so the line's capitals are where it visibly starts
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    // The badge's size before a name
                    .font(.system(size: 14))
                    // Drawn off until it comes into view, then drawn on; with Reduce Motion it is simply there
                    .symbolEffect(.drawOff, isActive: !isCheckDrawn && !reduceMotion)
                    // Centered on the title's capitals, as the AI mark is on its line
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + capHeight / 2 }

                Text("You're all caught up")
                    .font(.headline)
                    .fontWeight(.semibold)
            }

            Text(isAtTop ? "Nothing new since your last visit" : "Earlier loops are below")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .visibleTopAtCapHeight(of: .headline)
        .accessibilityElement(children: .combine)
        .onScrollVisibilityChange(threshold: 0.5) { isVisible in
            if isVisible {
                isCheckDrawn = true
            }
        }
    }
}

// MARK: - Preview
#Preview {
    HomeView()
        .environment(SheetRouter())
}

