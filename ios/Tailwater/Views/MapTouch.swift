import SwiftUI

/// The fingers (or the mouse) on the river map. It lies over the drawing and under the buttons and the card.
#if os(macOS)
struct MapTouch: View {
    let model: RiverMapModel
    let onTap: @MainActor (CGPoint) -> Void
    let onHold: @MainActor (CGPoint) -> Void
    @State private var last = CGSize.zero
    @State private var grown = 1.0

    var body: some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture { onTap($0) }
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { model.slide($0.translation.width - last.width, $0.translation.height - last.height); last = $0.translation }
                .onEnded { _ in last = .zero; model.settle() })
            .simultaneousGesture(MagnifyGesture()
                .onChanged { model.zoom($0.magnification / grown, about: $0.startLocation); grown = $0.magnification }
                .onEnded { _ in grown = 1; model.settle() })
    }
}
#elseif os(iOS)
/// UIKit's own gestures, because the map lies in a page that scrolls: a finger on the map must move the map and never the page.
struct MapTouch: UIViewRepresentable {
    let model: RiverMapModel
    let onTap: @MainActor (CGPoint) -> Void
    let onHold: @MainActor (CGPoint) -> Void

    func makeCoordinator() -> Fingers { Fingers(self) }
    func makeUIView(context: Context) -> UIView {
        let v = UIView(), f = context.coordinator
        let pan = UIPanGestureRecognizer(target: f, action: #selector(Fingers.pan)), hold = UILongPressGestureRecognizer(target: f, action: #selector(Fingers.hold))
        pan.maximumNumberOfTouches = 2
        hold.minimumPressDuration = 0.65
        hold.allowableMovement = 16   // a finger held on the water is never quite still
        for g in [pan, hold, UIPinchGestureRecognizer(target: f, action: #selector(Fingers.pinch)), UITapGestureRecognizer(target: f, action: #selector(Fingers.tap))] {
            g.delegate = f
            v.addGestureRecognizer(g)
        }
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.map = self }

    @MainActor final class Fingers: NSObject, UIGestureRecognizerDelegate {
        var map: MapTouch
        init(_ map: MapTouch) { self.map = map }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            g.setTranslation(.zero, in: g.view)
            if g.state == .began || g.state == .changed { map.model.slide(t.x, t.y) } else { map.model.settle() }
        }
        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            // One touch: a finger has already left. A trackpad's pinch has none.
            if g.state == .changed, g.numberOfTouches != 1 { map.model.zoom(g.scale, about: g.location(in: g.view)) }
            g.scale = 1
            if g.state == .ended || g.state == .cancelled { map.model.settle() }
        }
        @objc func tap(_ g: UITapGestureRecognizer) { map.onTap(g.location(in: g.view)) }
        @objc func hold(_ g: UILongPressGestureRecognizer) { if g.state == .began { map.onHold(g.location(in: g.view)) } }

        /// Two fingers may slide and pinch at once.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
            o.view === g.view && (g is UIPinchGestureRecognizer && o is UIPanGestureRecognizer || g is UIPanGestureRecognizer && o is UIPinchGestureRecognizer)
        }
        /// The page scrolls only when the finger isn't on the map. The swipe from the screen's edge that goes back still works.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy o: UIGestureRecognizer) -> Bool {
            o.view !== g.view && o is UIPanGestureRecognizer && !(o is UIScreenEdgePanGestureRecognizer)
        }
    }
}
#endif
