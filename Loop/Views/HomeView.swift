import SwiftUI

/// HomeView: Home feed using modular component architecture
/// Built with atomic components (PostHeader, PostContent, PostActions) + composite (PostCard)
struct HomeView: View {
    @State private var viewModel = HomeFeedViewModel()
    /// Pulls to refresh so far; each one sweeps the glass lens across the wordmark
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
        // For every topic's current look: posts carry the one they were written with
        .task {
            await topicDirectory.loadDirectory()
        }
        // Following topics, on their pages or in Discover, changes which posts Home shows
        .onChange(of: topicDirectory.shownTopicIds) { _, followed in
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
        let lastNewPostId = viewModel.lastNewPostId
        
        ForEach(viewModel.loops) { loop in
            let replies = viewModel.replyPreviews[loop.id]
            let isFirst = loop.id == firstLoopId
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
                
                if loop.id == lastNewPostId {
                    // The last new post: its divider ties a loop, and what you've seen before follows
                    CaughtUpBreak()
                    PostDivider()
                } else if !isLast {
                    // Divider between posts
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

/// Where the posts new since your last visit end and the ones you've seen begin: the last new post's divider ties a
/// loop at its middle the first time it comes into view, and "You're all caught up" sits under it, centered, set as a
/// post header's name and second line.
private struct CaughtUpBreak: View {
    /// 0 while the divider is straight, 1 once its loop is tied
    @State private var tie: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let capHeight = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits).capHeight
        BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
            // Twice as tall as the title's capitals, in whole points so the line stays on whole pixels. With Reduce
            // Motion the loop is simply there
            LoopedDivider(loopHeight: (capHeight * 2).rounded(), tie: reduceMotion ? 1 : tie)

            // The header's 4pt between the name's line and the second line
            VStack(spacing: 4) {
                Text("You're all caught up")
                    .font(.headline)
                    .fontWeight(.semibold)

                Text("Earlier loops are below")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .visibleTopAtCapHeight(of: .headline)
            .accessibilityElement(children: .combine)
        }
        .onScrollVisibilityChange(threshold: 0.5) { isVisible in
            guard isVisible, tie == 0 else { return }
            // Springs past the loop's size and settles, as a tied cord would
            withAnimation(.spring(duration: 0.9, bounce: 0.3)) {
                tie = 1
            }
        }
    }
}

/// A divider that ties one loop at its middle: as `tie` goes from 0 to 1 the line rises there, curls back over itself
/// and comes down across its own rise. Drawn in the divider's color, deepening to ink through the loop. The line sits
/// at the bottom of the frame, where a divider would, with the loop above it.
private struct LoopedDivider: View {
    let loopHeight: CGFloat
    var tie: CGFloat

    var body: some View {
        let line = LoopedLine(loopHeight: loopHeight, tie: tie)
        let lineWidth = CardLayoutConstants.dividerHeight
        GeometryReader { proxy in
            // Ink across the loop, fading back to the divider's color over the loop's width on each side
            let loopShare = LoopedLine.loopWidth(height: loopHeight) / max(proxy.size.width, 1)
            let ink = LinearGradient(
                stops: [
                    .init(color: .primary.opacity(0), location: 0.5 - loopShare * 1.5),
                    .init(color: .primary, location: 0.5 - loopShare / 2),
                    .init(color: .primary, location: 0.5 + loopShare / 2),
                    .init(color: .primary.opacity(0), location: 0.5 + loopShare * 1.5)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            ZStack {
                line.stroke(CardLayoutConstants.dividerColor, lineWidth: lineWidth)
                line.stroke(ink, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                    .opacity(min(tie, 1))
            }
        }
        .frame(height: loopHeight + lineWidth)
        // The hearts of a like burst land on the line, not on the loop
        .overlay(alignment: .bottom) {
            Color.clear
                .frame(height: lineWidth)
                .likeBurstShelf()
        }
        .padding(.horizontal, CardLayoutConstants.horizontalPadding)
        .accessibilityHidden(true)
    }
}

/// A line along its frame's bottom edge with one loop at its middle. The loop is the curve x = a u + r sin u,
/// y = r (1 - cos u) over one turn of u, measured up from the line: it leaves and rejoins the line level, and crosses
/// itself once r is more than a. r grows with `tie` to half the loop's height, and a is 0.3 of that, which rounds the
/// loop like a tied cord (a half made a thin cursive l, a quarter a circle with short legs); so the line first rises,
/// then curls into the loop.
private struct LoopedLine: Shape {
    let loopHeight: CGFloat
    var tie: CGFloat

    var animatableData: CGFloat {
        get { tie }
        set { tie = newValue }
    }

    /// a over the loop's full r
    private static let advanceRatio: CGFloat = 0.3

    /// How far along the line the loop runs: one turn of u, 2 pi a
    static func loopWidth(height: CGFloat) -> CGFloat {
        2 * .pi * advance(height: height)
    }

    private static func advance(height: CGFloat) -> CGFloat {
        height / 2 * advanceRatio
    }

    func path(in rect: CGRect) -> Path {
        let lineY = rect.maxY - CardLayoutConstants.dividerHeight / 2
        let advance = Self.advance(height: loopHeight)
        let radius = loopHeight / 2 * tie
        let start = rect.midX - Self.loopWidth(height: loopHeight) / 2
        let steps = 96

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: lineY))
        path.addLine(to: CGPoint(x: start, y: lineY))
        for step in 1...steps {
            let u = 2 * .pi * CGFloat(step) / CGFloat(steps)
            path.addLine(to: CGPoint(
                x: start + advance * u + radius * sin(u),
                y: lineY - radius * (1 - cos(u))
            ))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: lineY))
        return path
    }
}

// MARK: - Preview
#Preview {
    HomeView()
        .environment(SheetRouter())
}

