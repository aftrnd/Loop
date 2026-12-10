import SwiftUI
import UIKit

/// A topic's post about a story, read like a newspaper page and said once. A news topic's post is an article: the
/// publisher's headline in serif with the post's text as its standfirst. Any other topic's post is the post's text
/// alone, set as a post's. Then the story's photo, whole and with nothing over it, and a credit. The header above it
/// names the topic and the source. The whole story opens the link.
struct TopicStory: View {
    /// The post's text, written by Loop from the story
    let text: String
    let link: LoopLink
    /// Whether the topic's posts read as articles, under the publisher's headline
    let isArticle: Bool

    @Environment(\.openURL) private var openURL

    // The serif is set as a fixed size with `.fontDesign(.serif)`: under the app's rounded design, text styles asked
    // for the serif design render in SF, so these sizes scale with Dynamic Type themselves
    @ScaledMetric(relativeTo: .title2) private var headlineSize: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var standfirstSize: CGFloat = 17

    private static let photoHeight: CGFloat = 200

    private var headlineFont: UIFont {
        UIFont.serifSystemFont(ofSize: headlineSize, weight: .bold)
    }

    private var imageURL: URL? {
        link.imageURL.flatMap { URL(string: $0) }
    }

    var body: some View {
        Button {
            if let url = URL(string: link.url) {
                openURL(url)
            }
        } label: {
            // The post's part spacing between every part, from where one visibly ends to where the next starts. The
            // story visibly starts at its first capitals and ends at the credit's baseline
            BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing) {
                if isArticle {
                    article
                } else {
                    Text(text)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .visibleTopAtCapHeight(of: .body)
                }
                if imageURL != nil {
                    photo
                }
                // A credit, not part of the story, so a level quieter than the text
                Text("Summarized by Loop")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .visibleTopAtCapHeight(of: .footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.98))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isArticle ? "\(link.title). \(text) Summarized by Loop" : "\(text) Summarized by Loop")
        .accessibilityAddTraits(.isLink)
    }

    /// The publisher's headline and the post's text as its standfirst, both in serif. A headline almost always has
    /// descenders on its last line, and at this size they reach well into the gap below, so the standfirst starts the
    /// part spacing below where they end, not below the baseline
    private var article: some View {
        BaselineSpacedVStack(spacing: CardLayoutConstants.partSpacing - headlineFont.descender) {
            Text(link.title)
                .font(.system(size: headlineSize, weight: .bold))
                .fontDesign(.serif)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .visibleTopAtCapHeight(of: headlineFont)
            Text(text)
                .font(.system(size: standfirstSize))
                .fontDesign(.serif)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .visibleTopAtCapHeight(of: UIFont.serifSystemFont(ofSize: standfirstSize, weight: .regular))
        }
    }

    /// The story's photo, gray while it loads. Left under the photo, the gray would show through the clip's
    /// antialiased corners as a fringe
    private var photo: some View {
        Color.clear
            .frame(height: Self.photoHeight)
            .frame(maxWidth: .infinity)
            .overlay {
                CachedAsyncImage(url: imageURL, trimsEdges: true) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    Color(.systemGray5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: CardLayoutConstants.mediaCornerRadius, style: .continuous))
    }
}

#Preview {
    let link = LoopLink(
        url: "https://example.com/story",
        title: "Senate passes the transit bill in a 68 to 31 vote",
        source: "NPR",
        imageURL: "https://picsum.photos/seed/loop-capitol/1200/800",
        isLead: false
    )
    VStack(spacing: 40) {
        TopicStory(
            text: "The transit bill cleared the Senate with votes from both parties. It now goes to the House.",
            link: link,
            isArticle: true
        )
        TopicStory(
            text: "Call of Juarez: Gunslinger is free on Steam right now. The Kotaku article calls it one of the best cowboy games ever made.",
            link: link,
            isArticle: false
        )
    }
    .padding(20)
}
