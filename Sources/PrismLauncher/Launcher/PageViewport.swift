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
    let outgoingPages: Set<Int>
    @ViewBuilder let content: (Int, Bool) -> Content

    var body: some View {
        let stride = width * (rtl ? -1 : 1)
        ZStack(alignment: .top) {
            ForEach(indices, id: \.self) { index in
                content(index, index == page || index == dragOriginPage)
                    .frame(width: width, height: height, alignment: .top)
                    .offset(x: CGFloat(index) * stride)
                    .allowsHitTesting(index == page)
                    .accessibilityHidden(index != page)
                    .transition(.identity)
            }
        }
        .frame(width: width, height: height)
        .modifier(PageTranslation(position: position, restingOffset: -CGFloat(page) * stride))
        // The full-screen window clips the strip at the display edges.
    }

    private var indices: [Int] {
        let nearby = max(0, page - 1)...min(count - 1, page + 1)
        var indices = outgoingPages
        indices.formUnion(nearby)
        if let dragOriginPage { indices.insert(dragOriginPage) }
        return indices.filter { (0..<count).contains($0) }.sorted()
    }
}

private struct PageTranslation: ViewModifier {
    @ObservedObject var position: PagePosition
    let restingOffset: CGFloat

    func body(content: Content) -> some View {
        content.offset(x: restingOffset + position.offset)
    }
}

struct LauncherPageGrid: Layout {
    let metrics: LauncherGridMetrics

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: metrics.width, height: metrics.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = metrics.geometry.columns
        let cell = ProposedViewSize(width: metrics.cellWidth, height: metrics.cellHeight)
        for (index, view) in subviews.enumerated() {
            let x = Double(index % columns) * (metrics.cellWidth + metrics.horizontalSpacing)
            let y = Double(index / columns) * (metrics.cellHeight + metrics.verticalSpacing)
            view.place(at: CGPoint(x: bounds.minX + x + metrics.cellWidth / 2, y: bounds.minY + y),
                       anchor: .top, proposal: cell)
        }
    }
}
