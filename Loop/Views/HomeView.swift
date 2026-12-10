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
        let isCaughtUp = viewModel.isCaughtUp
        
        // Nothing new this visit: the feed opens on the caught-up line, over the posts you've seen
        if isCaughtUp {
            BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
                CaughtUpBreak()
                PostDivider()
            }
            // Its loop starts where a first post's avatar would
            .padding(.top, CardLayoutConstants.topPadding)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
        }
        
        ForEach(viewModel.loops) { loop in
            let replies = viewModel.replyPreviews[loop.id]
            let isFirst = loop.id == firstLoopId && !isCaughtUp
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

/// Where the posts new since your last visit end and the ones you've seen begin, or the top of the feed when nothing
/// is new: a divider with a loop tied at its middle, drawn the first time it comes into view, and "You're all caught
/// up" under it, centered, set as a post header's name and second line.
private struct CaughtUpBreak: View {
    /// 0 before the line is drawn, 1 once it is whole
    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let capHeight = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits).capHeight
        BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
            // Twice as tall as the title's capitals, in whole points so the line stays on whole pixels. With Reduce
            // Motion the line is simply there
            LoopedDivider(loopHeight: (capHeight * 2).rounded(), drawn: reduceMotion ? 1 : drawn)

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
            guard isVisible, drawn == 0 else { return }
            // Linear in time: the line's own pace (see `LoopedLine`) slows it through the loop
            withAnimation(.linear(duration: LoopedLine.drawDuration)) {
                drawn = 1
            }
        }
    }
}

/// A divider with one loop tied at its middle, drawn from the leading end as `drawn` goes from 0 to 1. Drawn in the
/// divider's color, deepening to ink through the loop. The line sits at the bottom of the frame, where a divider would,
/// with the loop above it.
private struct LoopedDivider: View {
    let loopHeight: CGFloat
    var drawn: CGFloat

    var body: some View {
        let line = LoopedLine(loopHeight: loopHeight, drawn: drawn)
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

/// A line along its frame's bottom edge with one loop at its middle, drawn from the leading end like a pen: quick
/// along the straight, slowing into the loop, going round it at a fifth of that pace, and picking up again after it.
/// `drawn` is the share of the drawing's time gone. The loop is the curve x = a u + r sin u, y = r (1 - cos u) over
/// one turn of u, measured up from the line: it leaves and rejoins the line level, and crosses itself since r is more
/// than a. r is half the loop's height and a is 0.3 of that, which rounds the loop like a tied cord (a half made a
/// thin cursive l, a quarter a circle with short legs).
private struct LoopedLine: Shape {
    let loopHeight: CGFloat
    var drawn: CGFloat

    var animatableData: CGFloat {
        get { drawn }
        set { drawn = newValue }
    }

    /// How long the line takes to draw
    static let drawDuration: TimeInterval = 1.6

    /// a over r
    private static let advanceRatio: CGFloat = 0.3
    /// How much longer a point of the loop takes to draw than a point of the straight
    private static let loopPace: CGFloat = 5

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
        let radius = loopHeight / 2
        let start = rect.midX - Self.loopWidth(height: loopHeight) / 2
        let steps = 96

        var path = Path()
        var loopLength: CGFloat = 0
        var point = CGPoint(x: start, y: lineY)
        path.move(to: CGPoint(x: rect.minX, y: lineY))
        path.addLine(to: point)
        for step in 1...steps {
            let u = 2 * .pi * CGFloat(step) / CGFloat(steps)
            let next = CGPoint(x: start + advance * u + radius * sin(u), y: lineY - radius * (1 - cos(u)))
            loopLength += hypot(next.x - point.x, next.y - point.y)
            path.addLine(to: next)
            point = next
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: lineY))

        guard drawn < 1 else { return path }
        let lead = start - rect.minX
        let length = lead + loopLength + (rect.maxX - point.x)
        let reach = Self.reach(at: max(drawn, 0), loop: lead...(lead + loopLength), ramp: Self.loopWidth(height: loopHeight),
                               length: length)
        return path.trimmedPath(from: 0, to: reach / max(length, 1))
    }

    /// How far along the line the pen is once `time` of the drawing has gone. Each point takes 1 on the straight and
    /// `loopPace` in the loop, easing between them over `ramp` on either side, so the pen never jumps speed.
    private static func reach(at time: CGFloat, loop: ClosedRange<CGFloat>, ramp: CGFloat, length: CGFloat) -> CGFloat {
        func pace(_ s: CGFloat) -> CGFloat {
            let into = smoothstep((s - loop.lowerBound + ramp) / ramp)
            let out = smoothstep((s - loop.upperBound) / ramp)
            return 1 + (loopPace - 1) * into * (1 - out)
        }
        func smoothstep(_ x: CGFloat) -> CGFloat {
            let t = min(max(x, 0), 1)
            return t * t * (3 - 2 * t)
        }
        // Time to each of a run of points along the line, then the point the time given has reached
        let samples = 240
        let step = length / CGFloat(samples)
        var times: [CGFloat] = [0]
        for i in 1...samples {
            let s = step * CGFloat(i)
            times.append(times[i - 1] + (pace(s - step) + pace(s)) / 2 * step)
        }
        let target = time * times[samples]
        guard let i = times.firstIndex(where: { $0 >= target }), i > 0 else { return 0 }
        let share = (target - times[i - 1]) / max(times[i] - times[i - 1], .ulpOfOne)
        return step * (CGFloat(i - 1) + share)
    }
}

// MARK: - Preview
#Preview {
    HomeView()
        .environment(SheetRouter())
}

