import SwiftUI

/// Atomic component: Post action buttons (like, comment, share, menu)
/// Single source of truth for all post action bars
struct PostActions: View {
    // MARK: - Properties
    
    // Like action
    let isLiked: Bool
    let likeCount: Int
    let onLike: () -> Void
    
    // Comment action
    let commentCount: Int
    let onComment: (() -> Void)?
    
    // Share action
    let onShare: (() -> Void)?
    
    // Menu action
    let onDelete: (() -> Void)?
    
    // Style
    let isReplyPreview: Bool // If true, shows arrow icon instead of bubble
    
    // Debug overlay
    let showDebugOverlay: Bool
    
    // Animation state
    /// The last like or unlike, which the heart pops or gives for
    @State private var pop = LikePop(count: 0, isLike: true)
    /// The heart's state from a tap until the post's own catches up, so it fills the instant it's tapped
    @State private var tappedLike: Bool?
    /// Hearts flying out of the like button. The feed row draws them (`likeBurstLayer()`), so they can land on the
    /// divider below the post
    @State private var bursts: [LikeBurst] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    
    init(
        isLiked: Bool,
        likeCount: Int,
        onLike: @escaping () -> Void,
        commentCount: Int,
        onComment: (() -> Void)?,
        onShare: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        isReplyPreview: Bool = false,
        showDebugOverlay: Bool = false
    ) {
        self.isLiked = isLiked
        self.likeCount = likeCount
        self.onLike = onLike
        self.commentCount = commentCount
        self.onComment = onComment
        self.onShare = onShare
        self.onDelete = onDelete
        self.isReplyPreview = isReplyPreview
        self.showDebugOverlay = showDebugOverlay
    }
    
    // MARK: - Body
    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            // Like button
            likeButton
                .padding(.trailing, space(after: "heart", count: likeCount, before: symbol(after: .like)))
                .contentShape(Rectangle())

            // Comment button
            if let onComment = onComment {
                commentButton(action: onComment)
                    .padding(.trailing, space(after: commentSymbol, count: commentCount, before: symbol(after: .comment)))
                    .contentShape(Rectangle())
            }

            // Share button
            if let onShare = onShare {
                shareButton(action: onShare)
                    .contentShape(Rectangle())
            }

            Spacer()
            
            // Menu (delete)
            if let onDelete = onDelete {
                menuButton(onDelete: onDelete)
            }
        }
        .frame(maxWidth: .infinity)
        .alignmentGuide(.visibleTop) { $0[.top] + CardLayoutConstants.actionIconInset }
        .alignmentGuide(.visibleBottom) { $0[.bottom] - CardLayoutConstants.actionIconInset }
        .background(showDebugOverlay ? Color.orange.opacity(0.1) : Color.clear) // Debug: Actions background
        .overlay(
            Group {
                if showDebugOverlay {
                    Rectangle()
                        .stroke(Color.red, lineWidth: 1)
                }
            }
        )
    }
    
    // MARK: - Subviews
    
    private var likeButton: some View {
        Button {
            like()
        } label: {
            HStack(spacing: 4) {
                LikeHeart(isLiked: tappedLike ?? isLiked, pop: pop, isGentle: reduceMotion, bursts: bursts)

                if likeCount > 0 {
                    Text(Self.countLabel(likeCount))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(likeCount)))
                }
            }
        }
        .buttonStyle(LikeButtonStyle())
        .onChange(of: isLiked) {
            tappedLike = nil
        }
    }
    
    private func commentButton(action: @escaping () -> Void) -> some View {
        Button(action: {
            // Haptic feedback
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
            
            action()
        }) {
            HStack(spacing: 4) {
                Image(systemName: commentSymbol)
                    .font(.system(size: CardLayoutConstants.actionButtonIconSize, weight: .medium))
                    .foregroundColor(.secondary)
                
                if commentCount > 0 {
                    Text(Self.countLabel(commentCount))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(commentCount)))
                }
            }
        }
        .buttonStyle(.pressable)
    }
    
    private func shareButton(action: @escaping () -> Void) -> some View {
        Button(action: {
            // Haptic feedback
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
            
            action()
        }) {
            Image(systemName: "paperplane")
                .font(.system(size: CardLayoutConstants.actionButtonIconSize, weight: .medium))
                .foregroundColor(.secondary)
        }
        .buttonStyle(.pressable)
    }
    
    private func menuButton(onDelete: @escaping () -> Void) -> some View {
        Menu {
            Button("Delete", role: .destructive) {
                // Haptic feedback
                let impactFeedback = UINotificationFeedbackGenerator()
                impactFeedback.notificationOccurred(.warning)
                
                onDelete()
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: CardLayoutConstants.actionButtonIconSize, weight: .medium))
                .foregroundColor(.secondary)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }
    
    // MARK: - Spacing

    private enum Action {
        case like, comment
    }

    private var commentSymbol: String {
        isReplyPreview ? "arrowshape.turn.up.left" : "bubble.left"
    }

    private static func countLabel(_ count: Int) -> String {
        count > 99 ? "99+" : "\(count)"
    }

    /// The symbol of the button after `action`'s, if there is one
    private func symbol(after action: Action) -> String? {
        switch action {
        case .like: onComment != nil ? commentSymbol : (onShare != nil ? "paperplane" : nil)
        case .comment: onShare != nil ? "paperplane" : nil
        }
    }

    /// The space after a button, so the next button's symbol visibly starts the feed's part spacing after this one
    /// visibly ends: after its symbol's ink, or its count's when it shows one. A count that rolls over can move the
    /// next button a point or two, along with the roll.
    private func space(after symbol: String, count: Int, before next: String?) -> CGFloat {
        guard let next else { return 0 }
        let end = count > 0
            ? countFont.trailingSideBearing(of: Self.countLabel(count))
            : Self.bearings(of: symbol).trailing
        return CardLayoutConstants.partSpacing - end - Self.bearings(of: next).leading
    }

    /// The face the counts are set in: the caption, rounded under the app's root, with its digits all one width
    private var countFont: UIFont {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let font = UIFont.roundedSystemFont(.caption1, weight: .regular, compatibleWith: traits)
        let tabular = font.fontDescriptor.addingAttributes([.featureSettings: [[
            UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
            UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector
        ]]])
        return UIFont(descriptor: tabular, size: font.pointSize)
    }

    /// How far a symbol's ink sits inside its frame's leading and trailing edges, at the buttons' size and weight
    private static func bearings(of symbol: String) -> (leading: CGFloat, trailing: CGFloat) {
        guard let ink = SymbolInk.measure(symbol, pointSize: CardLayoutConstants.actionButtonIconSize, weight: .medium)
        else { return (0, 0) }
        return (ink.box.minX, ink.frame.width - ink.box.maxX)
    }

    // MARK: - Like

    /// Fills or empties the heart at once, with its pop and its feel, then likes. Hearts fly only for a like, and not
    /// with Reduce Motion on
    private func like() {
        let isLike = !(tappedLike ?? isLiked)
        tappedLike = isLike
        pop = LikePop(count: pop.count + 1, isLike: isLike)
        if isLike {
            LikeHaptics.liked()
            if !reduceMotion {
                let burst = LikeBurst.make()
                bursts.append(burst)
                Task {
                    try? await Task.sleep(for: .seconds(LikeBurst.duration))
                    bursts.removeAll { $0.id == burst.id }
                }
            }
        } else {
            LikeHaptics.unliked()
        }
        onLike()
    }
}

// MARK: - Heart

/// A like or an unlike, counted so each one plays
private struct LikePop: Equatable {
    let count: Int
    let isLike: Bool
}

private extension EnvironmentValues {
    @Entry var isLikePressed = false
}

/// Hands the press to the heart alone, so the count beside it stays put
private struct LikeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.isLikePressed, configuration.isPressed)
    }
}

/// The like button's heart. It sinks under a finger the moment it touches; a like fills it red at once and it pops
/// past its size and springs back, straight up and down; an unlike empties it and it gives a little. With Reduce
/// Motion the pop is smaller.
private struct LikeHeart: View {
    let isLiked: Bool
    let pop: LikePop
    let isGentle: Bool
    let bursts: [LikeBurst]

    @Environment(\.isLikePressed) private var isPressed

    var body: some View {
        Image(systemName: isLiked ? "heart.fill" : "heart")
            .font(.system(size: CardLayoutConstants.actionButtonIconSize, weight: .medium))
            .foregroundStyle(isLiked ? Color.red : Color.secondary)
            // Filled the instant it's liked, not faded in with the count's roll; the pop is the motion
            .contentTransition(.identity)
            .transaction { $0.animation = nil }
            .scaleEffect(isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: isPressed)
            .keyframeAnimator(initialValue: 1.0, trigger: pop) { content, scale in
                content.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(pop.isLike ? (isGentle ? 1.1 : 1.25) : 0.85, duration: pop.isLike ? 0.09 : 0.08)
                    SpringKeyframe(1.0, duration: 0.35, spring: pop.isLike ? .bouncy(duration: 0.3) : .snappy)
                }
            }
            // The bursts start from the heart's own frame, outside its press and pop
            .likeBurstSource(bursts)
    }
}

// MARK: - Preview
#Preview {
    VStack(spacing: 20) {
        // Liked post with counts
        PostActions(
            isLiked: true,
            likeCount: 42,
            onLike: {},
            commentCount: 8,
            onComment: {},
            onShare: {},
            onDelete: {}
        )
        .padding()
        .background(Color(.systemBackground))
        
        // Unliked post
        PostActions(
            isLiked: false,
            likeCount: 0,
            onLike: {},
            commentCount: 0,
            onComment: {},
            onShare: nil,
            onDelete: nil
        )
        .padding()
        .background(Color(.systemBackground))
        
        // High counts
        PostActions(
            isLiked: true,
            likeCount: 150,
            onLike: {},
            commentCount: 99,
            onComment: {},
            onShare: {},
            onDelete: {}
        )
        .padding()
        .background(Color(.systemBackground))
    }
    .likeBurstLayer()
    .background(Color(.systemGroupedBackground))
}

