import SwiftUI

// The small touches that make each style feel like what it's made of: Museum is paper and ink, Classic is glass and light.

extension View {
    /// Settles into place, each a moment after the one before. Paper is laid down slightly crooked, glass comes into focus.
    func settles(_ order: Int) -> some View { modifier(Settle(order: order)) }
}

private struct Settle: ViewModifier {
    var order: Int
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var there = false
    func body(content: Content) -> some View {
        let off = !there && !still, paper = Look.museum
        content
            .rotationEffect(.degrees(off && paper ? (order.isMultiple(of: 2) ? -2.5 : 2) : 0), anchor: .bottomLeading)
            .scaleEffect(off && !paper ? 0.95 : 1)
            .blur(radius: off && !paper ? 8 : 0)
            .offset(y: off ? 22 : 0)
            .opacity(there ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: paper ? 0.6 : 0.5, bounce: paper ? 0.3 : 0.1).delay(Double(min(order, 6)) * 0.06)) { there = true } }
    }
}

/// The fibers in the museum's paper. Drawn once and tiled, so it costs nothing to keep on screen.
struct Grain: View {
    @Environment(\.colorScheme) private var scheme
    private static let tile: Image = {
        let n = 256
        var seed: UInt64 = 37
        func next() -> UInt64 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return seed >> 33 }
        var px = [UInt8](repeating: 0, count: n * n)
        for i in px.indices { px[i] = UInt8(next() % 70) }
        // A few longer fibers among the specks, wrapping round so the tiles don't show.
        for _ in 0..<34 {
            var x = Double(next() % UInt64(n)), y = Double(next() % UInt64(n))
            let a = Double(next() % 628) / 100
            for _ in 0..<(5 + Int(next() % 9)) { px[(Int(y) + n) % n * n + (Int(x) + n) % n] = 120; x += cos(a); y += sin(a) }
        }
        let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)!
        return Image(c.makeImage()!, scale: 3, label: Text(""))
    }()
    var body: some View {
        Self.tile.renderingMode(.template).resizable(resizingMode: .tile).foregroundStyle(Look.ink.opacity(scheme == .dark ? 0.11 : 0.13))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Light catching the rim of a piece of glass, or the cut edge of a sheet of paper.
struct Rim<S: Shape>: View {
    var shape: S
    var body: some View {
        Group {
            if Look.museum { shape.stroke(Look.ink.opacity(0.16), lineWidth: 1) }
            else { shape.stroke(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.06), .white.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// You made it. The museum's dot crosses its horizon and the sun comes up; Classic closes a ring of light round a tick.
struct Arrived: View {
    var place: String
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var t = 0.0
    @State private var up = false
    var body: some View {
        HStack(spacing: 24) {
            Group {
                if Look.museum {
                    ZStack(alignment: .bottom) {
                        Circle().fill(Look.accent).frame(width: 30, height: 30).offset(y: up ? -4 : 32)
                            .frame(width: 84, height: 46, alignment: .bottom)
                            .mask(alignment: .bottom) { Rectangle().frame(height: 60).offset(y: -14) }
                        Horizon(value: t).frame(width: 84, height: 16)
                    }
                } else {
                    ZStack {
                        Circle().trim(from: 0, to: t).stroke(Look.accent, style: .init(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                            .shadow(color: Look.accent.opacity(0.7), radius: 8)
                        Image(systemName: "checkmark").font(.title2.bold()).foregroundStyle(Look.accent).scaleEffect(up ? 1 : 0.2).opacity(up ? 1 : 0)
                    }
                    .frame(width: 50, height: 50)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("You've arrived").font(.title3.weight(Look.heavy))
                Text(place).font(.subheadline).foregroundStyle(Look.ink.opacity(0.8)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .sensoryFeedback(.success, trigger: up)
        .onAppear {
            guard !still else { t = 1; up = true; return }
            withAnimation(.easeInOut(duration: 0.9)) { t = 1 }
            withAnimation(.spring(duration: 0.7, bounce: 0.35).delay(0.75)) { up = true }
        }
    }
}
