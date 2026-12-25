import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
#if os(macOS)
import AppKit
#endif

// MARK: - GrainOverlay
// A subtle film-grain texture layered over the app canvas. Inspired by Arc
// browser's atmospheric noise — gives the deep theme surfaces a sense of
// depth without competing with content.
//
// A single 256×256 grayscale noise tile is baked once via CoreImage at first
// access, then tiled across the receiver. Blend mode is `.plusLighter`:
// `softLight` collapses to a near no-op on the near-black theme surfaces
// because the formula scales with background luminance. `plusLighter` adds
// the noise's gray values directly to whatever sits underneath, so the
// grain reads on darks and lights alike.

private enum GrainTexture {
    /// Lazily generated once per process. The tile is small (256×256) and
    /// repeats — cheaper than redrawing a full-window noise field and avoids
    /// re-baking the random pattern every theme/intensity change.
    static let image: Image = {
        let context = CIContext(options: nil)
        let filter = CIFilter.randomGenerator()
        let extent = CGRect(x: 0, y: 0, width: 256, height: 256)
        guard let noise = filter.outputImage?.cropped(to: extent) else {
            return Image(systemName: "square")
        }
        // CIRandomGenerator produces RGB noise; desaturate so the tile reads
        // as pure luminance grain that any theme palette can absorb.
        let mono = CIFilter.colorMonochrome()
        mono.inputImage = noise
        mono.color = CIColor(red: 1, green: 1, blue: 1)
        mono.intensity = 1.0
        guard let output = mono.outputImage,
              let cgImage = context.createCGImage(output, from: extent) else {
            return Image(systemName: "square")
        }
        #if os(macOS)
        let nsImage = NSImage(cgImage: cgImage, size: extent.size)
        return Image(nsImage: nsImage)
        #else
        return Image(decorative: cgImage, scale: 1.0)
        #endif
    }()
}

struct GrainOverlay: View {
    let intensity: Double

    var body: some View {
        if intensity <= 0 {
            EmptyView()
        } else {
            GrainTexture.image
                .resizable(resizingMode: .tile)
                .opacity(intensity)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    /// Lays a tiled grain texture across the receiver at the given intensity.
    /// Non-interactive — passes hits straight through.
    func grainOverlay(_ intensity: Double) -> some View {
        #if os(iOS)
        // To the physical edges: stopping at the safe area left a smooth,
        // darker plate behind the status bar and under the tab bar.
        overlay(GrainOverlay(intensity: intensity).ignoresSafeArea())
        #else
        overlay(GrainOverlay(intensity: intensity))
        #endif
    }
}

// MARK: - Preview

#Preview("GrainOverlay") {
    VStack(spacing: AppSpacing.lg) {
        ForEach([0.0, 0.05, 0.10, 0.18], id: \.self) { level in
            ZStack {
                Color.appSurface
                Text(String(format: "%.2f", level))
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appOnSurface)
            }
            .frame(height: 80)
            .grainOverlay(level)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        }
    }
    .padding(AppSpacing.xl)
    .frame(width: 360)
    .background(Color.appSurface)
}
