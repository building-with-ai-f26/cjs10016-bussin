import SwiftUI

/// A stop on the map. On one route: a white dot ringed in that route's color. Where routes
/// share a street: one white pill laid across all their strands, like the Transit app, so a
/// ribbon of five routes reads as one stop. Chris picked this mix on Dec 7, after trying dots,
/// pills, and quiet beads on their own.
struct StopMarker: View {
    /// The ring's color, for a dot.
    let color: Color
    /// The dot's width, or the pill's thickness: it grows as you zoom in.
    let size: CGFloat
    /// The pill's length across the ribbon, in points. Nil for a dot.
    var pillLength: CGFloat?
    /// Which way the pill lies on screen, degrees clockwise.
    var angle: Double = 0

    var body: some View {
        Group {
            if let pillLength {
                Capsule()
                    .fill(.white)
                    .stroke(Color(white: 0.18), lineWidth: outline)
                    .frame(width: max(pillLength, size), height: size)
                    .rotationEffect(.degrees(angle))
            } else {
                Circle()
                    .fill(.white)
                    .stroke(color, lineWidth: ring)
                    .frame(width: size, height: size)
            }
        }
        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
        .frame(width: 32, height: 32)       // tap target
        .contentShape(Rectangle())
        .animation(.spring(duration: 0.3), value: size)
    }

    private var ring: CGFloat { size >= 14 ? 3 : size >= 10 ? 2.5 : 2 }
    private var outline: CGFloat { size >= 14 ? 2 : 1.5 }
}

#Preview {
    HStack(spacing: 8) {
        StopMarker(color: .pink, size: 11)
        StopMarker(color: .orange, size: 17)
        StopMarker(color: .gray, size: 14, pillLength: 34, angle: 30)
    }
    .padding()
    .background(.gray)
}
