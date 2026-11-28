import SwiftUI

@MainActor
final class PagePosition: ObservableObject {
    @Published var offset: CGFloat = 0
}

struct PageViewport<Content: View>: View {
    let position: PagePosition
    let page: Int
    let count: Int
    let width: CGFloat
    let height: CGFloat
    let rtl: Bool
    let dragOriginPage: Int?
    @ViewBuilder let content: (Int) -> Content

    var body: some View {
        let stride = width + 14
        ZStack(alignment: .topLeading) {
            ForEach(indices, id: \.self) { index in
                content(index)
                    .frame(width: width, height: height, alignment: .top)
                    .offset(x: CGFloat(index - page) * stride * (rtl ? -1 : 1))
                    .allowsHitTesting(index == page)
                    .accessibilityHidden(index != page)
                    .transition(.identity)
            }
        }
        .frame(width: width, height: height)
        .modifier(PageTranslation(position: position))
        .clipped()
    }

    private var indices: [Int] {
        let nearby = max(0, page - 1)...min(count - 1, page + 1)
        guard let dragOriginPage, (0..<count).contains(dragOriginPage),
              !nearby.contains(dragOriginPage) else { return Array(nearby) }
        return (Array(nearby) + [dragOriginPage]).sorted()
    }
}

private struct PageTranslation: ViewModifier {
    @ObservedObject var position: PagePosition

    func body(content: Content) -> some View {
        content.offset(x: position.offset)
    }
}
