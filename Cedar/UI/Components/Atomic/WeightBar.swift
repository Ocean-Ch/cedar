import SwiftUI

/// A position's share of its account as a thin filled track.
struct WeightBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.appSurfaceContainerHigh)
                Capsule()
                    .fill(Color.appPrimary.opacity(0.7))
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
    }
}
