import SwiftUI

/// A stop on the map, like a transit map's: a white dot ringed in the color of the route it
/// serves. A stop on several routes gets a ring split into their colors, in letter order. Chris
/// picked this on Dec 7 over a pill laid across the ribbon and over quiet white beads.
struct StopMarker: View {
    /// One color per route the stop serves; gray for a route drawn in gray.
    let colors: [Color]
    /// The dot's width: it grows as you zoom in.
    let size: CGFloat

    var body: some View {
        let ring: CGFloat = size >= 14 ? 3 : size >= 10 ? 2.5 : 2
        let n = max(1, colors.count)
        ZStack {
            Circle().fill(.white)
            ForEach(0..<n, id: \.self) { i in
                Circle()
                    .inset(by: ring / 2)
                    .trim(from: CGFloat(i) / CGFloat(n), to: CGFloat(i + 1) / CGFloat(n))
                    .stroke(colors.indices.contains(i) ? colors[i] : Color(.systemGray), lineWidth: ring)
                    .rotationEffect(.degrees(-90))      // the first color starts at the top
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
        .frame(width: 32, height: 32)       // tap target
        .contentShape(Circle())
        .animation(.spring(duration: 0.3), value: size)
    }
}

#Preview {
    HStack(spacing: 0) {
        StopMarker(colors: [.pink], size: 10)
        StopMarker(colors: [.pink, .orange, .green], size: 14)
        StopMarker(colors: [.pink, .orange, .green, .blue, .cyan], size: 20)
    }
    .padding()
    .background(.gray)
}
