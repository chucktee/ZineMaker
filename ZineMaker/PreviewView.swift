import SwiftUI

/// Flip-through preview of the folded zine: front cover, three inside spreads, back cover.
struct PreviewView: View {
    let zine: ZineData
    let onClose: () -> Void

    /// 0 = front cover, then the inside spreads, then the back cover. Fractions are mid-turn.
    @State private var position: Double = 0

    /// Index of the last state (the back cover).
    private var last: Int { zine.format.slotCount }

    private var target: Int { Int(position.rounded()) }

    var body: some View {
        GeometryReader { geo in
            let page = zine.pageSize
            let zoom = max(0.1, min((geo.size.width - 160) / (page.width * 2),
                                    (geo.size.height - 150) / page.height))
            ZStack {
                Color.black.opacity(0.82)
                    .onTapGesture(perform: onClose)

                VStack(spacing: 18) {
                    HStack(spacing: 20) {
                        arrow("chevron.left", enabled: target > 0) { turn(-1) }
                            .keyboardShortcut(.leftArrow, modifiers: [])
                        FlipBook(zine: zine, position: position)
                            .environment(\.imageTone, ImageTone(powers: zine.tonePowers()))
                            .frame(width: page.width * 2, height: page.height)
                            .scaleEffect(zoom)
                            .frame(width: page.width * 2 * zoom, height: page.height * zoom)
                            .overlay {
                                // Click the right half to go forward, the left half to go back.
                                HStack(spacing: 0) {
                                    Color.clear.contentShape(Rectangle()).onTapGesture { turn(-1) }
                                    Color.clear.contentShape(Rectangle()).onTapGesture { turn(1) }
                                }
                            }
                        arrow("chevron.right", enabled: target < last) { turn(1) }
                            .keyboardShortcut(.rightArrow, modifiers: [])
                    }
                    HStack(spacing: 14) {
                        Text(caption)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(minWidth: 140)
                        Button("Done", action: onClose)
                            .keyboardShortcut(.cancelAction)
                    }
                    Text("Click a page or use ← → to turn. Esc closes.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var caption: String {
        switch target {
        case 0: return "Front cover"
        case last: return "Back cover"
        default:
            let place = Imposition.pages(slot: target)
            return "Pages \(Imposition.shortName(place.left))–\(Imposition.shortName(place.right))"
        }
    }

    private func turn(_ delta: Int) {
        let next = min(max(target + delta, 0), last)
        guard next != target else { return }
        withAnimation(.easeInOut(duration: 0.55)) { position = Double(next) }
    }

    private func arrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.25))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Draws the open booklet at any point of a page turn. Animatable, so changing `position`
/// inside `withAnimation` swings the leaf over the spine.
struct FlipBook: View, Animatable {
    let zine: ZineData
    var position: Double

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    private enum Side { case left, right }

    var body: some View {
        let page = zine.pageSize
        let last = zine.format.slotCount
        let clamped = min(max(position, 0), Double(last))
        let from = min(Int(clamped.rounded(.down)), last)
        let progress = clamped - Double(from)

        ZStack(alignment: .topLeading) {
            // What lies flat underneath the turning leaf.
            half(state: from, side: .left)
            half(state: from + 1, side: .right)
                .offset(x: page.width)

            // The leaf itself: its front until it stands upright, its back after that.
            if progress < 0.5 {
                half(state: from, side: .right)
                    .overlay(Color.black.opacity(progress * 0.5))
                    .rotation3DEffect(.degrees(-180 * progress), axis: (x: 0, y: 1, z: 0),
                                      anchor: .leading, perspective: 0.35)
                    .offset(x: page.width)
            } else {
                half(state: from + 1, side: .left)
                    .overlay(Color.black.opacity((1 - progress) * 0.5))
                    .rotation3DEffect(.degrees(180 * (1 - progress)), axis: (x: 0, y: 1, z: 0),
                                      anchor: .trailing, perspective: 0.35)
            }

            // Spine shadow.
            LinearGradient(colors: [.clear, .black.opacity(0.18), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 14, height: page.height)
                .offset(x: page.width - 7)
                .allowsHitTesting(false)
        }
        .frame(width: page.width * 2, height: page.height, alignment: .topLeading)
    }

    /// One side of the booklet in a given state; empty where there is no page
    /// (left of the front cover, right of the back cover).
    @ViewBuilder
    private func half(state: Int, side: Side) -> some View {
        let page = zine.pageSize
        let last = zine.format.slotCount
        if state == 0, side == .right {
            pageView(slot: 0, side: .right)         // front cover
        } else if state == last, side == .left {
            pageView(slot: 0, side: .left)          // back cover
        } else if state > 0, state < last {
            pageView(slot: state, side: side)
        } else {
            Color.clear.frame(width: page.width, height: page.height)
        }
    }

    @ViewBuilder
    private func pageView(slot index: Int, side: Side) -> some View {
        let page = zine.pageSize
        let slot = zine.slots[index]
        Group {
            if slot.merged {
                // Half of a landscape spread.
                PanelView(panel: .constant(slot.wide), ref: PanelRef(slot: index, part: .wide),
                          size: CGSize(width: page.width * 2, height: page.height),
                          selection: .constant(.none), editing: false)
                    .frame(width: page.width, height: page.height,
                           alignment: side == .left ? .leading : .trailing)
                    .clipped()
            } else {
                PanelView(panel: .constant(side == .left ? slot.left : slot.right),
                          ref: PanelRef(slot: index, part: side == .left ? .left : .right),
                          size: page, selection: .constant(.none), editing: false)
            }
        }
        .frame(width: page.width, height: page.height)
    }
}
