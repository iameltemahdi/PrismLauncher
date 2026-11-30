import SwiftUI

struct EmptySpaceGesture: ViewModifier {
    let paged: Bool
    let controller: AppController
    let click: () -> Void
    @GestureState private var tracking = false
    @State private var region = UUID()

    @ViewBuilder
    func body(content: Content) -> some View {
        if paged {
            content
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .updating($tracking) { _, active, _ in active = true }
                        .onChanged { value in controller.trackEmptySpace(value.translation, region: region) }
                        .onEnded { value in
                            if controller.finishEmptySpace(value.translation, predicted: value.predictedEndTranslation,
                                                           region: region) {
                                click()
                            }
                        }
                )
                .onChange(of: tracking) { _, active in
                    guard !active else { return }
                    Task { @MainActor in
                        // SwiftUI can reset gesture state before it delivers the release.
                        await Task.yield()
                        controller.cancelEmptySpace(region: region)
                    }
                }
        } else {
            content.onTapGesture(perform: click)
        }
    }
}
