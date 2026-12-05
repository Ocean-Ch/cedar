import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - AutoSum
// Drag a rectangle over any money screen and Cedar totals the figures inside
// it — a spreadsheet's status-bar sum, without the spreadsheet.
//
// Three pieces:
//   • `.autoSummable(id:amount:currency:)` on a view that *is* a figure — a
//     transaction row, an account card. It reports its whole frame, so a drag
//     across a row's merchant name counts the row; the user should not have to
//     aim at the number.
//   • `.autoSumViewport()` on a ScrollView. A row scrolled out of sight still
//     has a frame (above or below the viewport, often under a header) and must
//     not be caught by a drag drawn there; entries inside are clipped to it.
//   • `.autoSumSurface(resetWhen:)` once, on the pane that hosts the screens.
//     It owns the drag, draws the marquee and the result, and only reacts when
//     the screen shows at least one figure — dragging across Settings does
//     nothing.
//
// What counts: a figure counts once (by id) however many times it is caught.
// `.total` figures (a card's rollup, a hero) only count when no `.item`
// figures are caught — a drag across a category card and its rows sums the
// rows rather than adding the card's total on top of them.
//
// macOS only. On touch a drag is a scroll and a long-press is the row's
// action menu, so the gesture has no free slot there; the modifiers are inert.

enum AutoSumTier {
    /// A single figure: a transaction, an account balance, a category's spend.
    case item
    /// A rollup of figures that may also be on screen.
    case total
}

struct AutoSumEntry {
    let id: AnyHashable
    let amount: Decimal
    let currency: String
    let tier: AutoSumTier
    let bounds: Anchor<CGRect>
    var viewport: Anchor<CGRect>?
}

struct AutoSumKey: PreferenceKey {
    static var defaultValue: [AutoSumEntry] { [] }
    static func reduce(value: inout [AutoSumEntry], nextValue: () -> [AutoSumEntry]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    /// Marks this view as a figure a drag-to-sum can catch.
    func autoSummable(
        id: some Hashable,
        amount: Decimal,
        currency: String,
        tier: AutoSumTier = .item
    ) -> some View {
        // `transform…` appends rather than replacing, so a summable card
        // keeps the summable rows inside it.
        transformAnchorPreference(key: AutoSumKey.self, value: .bounds) { entries, bounds in
            entries.append(AutoSumEntry(
                id: AnyHashable(id), amount: amount, currency: currency,
                tier: tier, bounds: bounds
            ))
        }
    }

    /// Clips the figures inside this scroll view to what it shows.
    func autoSumViewport() -> some View {
        transformAnchorPreference(key: AutoSumKey.self, value: .bounds) { entries, viewport in
            // Innermost viewport wins: only fill entries not already clipped.
            for index in entries.indices where entries[index].viewport == nil {
                entries[index].viewport = viewport
            }
        }
    }

    /// Withholds this subtree's figures — for a screen kept alive beneath a
    /// pushed one, whose rows still lay out but aren't on screen.
    func autoSumHidden(_ hidden: Bool) -> some View {
        transformPreference(AutoSumKey.self) { entries in
            if hidden { entries = [] }
        }
    }

    /// Hosts drag-to-sum for everything inside. `resetWhen` clears a standing
    /// result when it changes (switching screens).
    func autoSumSurface(resetWhen key: some Equatable) -> some View {
        #if os(macOS)
        modifier(AutoSumSurface(resetKey: key))
        #else
        self
        #endif
    }
}

// MARK: - Totals

/// What a set of caught figures adds up to. Pure, so it's testable apart
/// from any geometry.
struct AutoSumResult: Equatable {
    /// One total per currency, in first-seen order. Currencies are never
    /// converted: a sum of CAD and USD rows reads "CA$… · US$…".
    let totals: [(currency: String, amount: Decimal)]
    let count: Int

    static func == (lhs: AutoSumResult, rhs: AutoSumResult) -> Bool {
        lhs.count == rhs.count
            && lhs.totals.map(\.currency) == rhs.totals.map(\.currency)
            && lhs.totals.map(\.amount) == rhs.totals.map(\.amount)
    }

    /// `figures` in on-screen order; duplicates by id count once.
    init(figures: [(id: AnyHashable, amount: Decimal, currency: String, tier: AutoSumTier)]) {
        let hasItems = figures.contains { $0.tier == .item }
        var seen = Set<AnyHashable>()
        var order: [String] = []
        var sums: [String: Decimal] = [:]
        var count = 0
        for figure in figures where (!hasItems || figure.tier == .item) {
            guard seen.insert(figure.id).inserted else { continue }
            if sums[figure.currency] == nil { order.append(figure.currency) }
            sums[figure.currency, default: 0] += figure.amount
            count += 1
        }
        self.totals = order.map { ($0, sums[$0] ?? 0) }
        self.count = count
    }

    /// Plain figures for the pasteboard — "-1234.50", or one per line when
    /// several currencies were caught ("-1234.50 CAD").
    var pasteboardText: String {
        if totals.count == 1, let only = totals.first {
            return "\(only.amount)"
        }
        return totals.map { "\($0.amount) \($0.currency)" }.joined(separator: "\n")
    }
}

#if os(macOS)

// MARK: - Surface

private struct AutoSumSurface<Key: Equatable>: ViewModifier {
    let resetKey: Key

    /// The rectangle being dragged, in the surface's own space.
    @State private var marquee: CGRect?
    /// What the last finished drag caught. Highlights follow these ids as the
    /// rows scroll; the marquee itself is gone once the mouse is up.
    @State private var caught: Set<AnyHashable>?

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .named(AutoSumSurfaceSpace.name))
                    .onChanged { drag in
                        caught = nil
                        marquee = CGRect(
                            x: min(drag.startLocation.x, drag.location.x),
                            y: min(drag.startLocation.y, drag.location.y),
                            width: abs(drag.location.x - drag.startLocation.x),
                            height: abs(drag.location.y - drag.startLocation.y)
                        )
                    }
                    .onEnded { _ in
                        // The overlay freezes what the marquee caught — it's
                        // the one holding resolved geometry.
                        marqueeReleased = true
                    }
            )
            // Any click puts a standing result away.
            .simultaneousGesture(TapGesture().onEnded { caught = nil })
            .overlayPreferenceValue(AutoSumKey.self) { entries in
                GeometryReader { proxy in
                    AutoSumOverlay(
                        entries: entries,
                        proxy: proxy,
                        marquee: $marquee,
                        marqueeReleased: $marqueeReleased,
                        caught: $caught
                    )
                }
            }
            // A surface owns what it sums; an enclosing one never sees these
            // figures (and so never draws a second marquee over them).
            .autoSumHidden(true)
            // Outermost, so the drag (on the content) and the overlay share
            // one space and the overlay can place the marquee exactly.
            .coordinateSpace(.named(AutoSumSurfaceSpace.name))
            .onChange(of: resetKey) { _, _ in
                caught = nil
                marquee = nil
            }
    }

    @State private var marqueeReleased = false
}

fileprivate enum AutoSumSurfaceSpace {
    static let name = "cedar.autosum"
}

// MARK: - Overlay

private struct AutoSumOverlay: View {
    let entries: [AutoSumEntry]
    let proxy: GeometryProxy
    @Binding var marquee: CGRect?
    @Binding var marqueeReleased: Bool
    @Binding var caught: Set<AnyHashable>?

    @State private var chipSize: CGSize = .zero

    /// An entry resolved to where it actually shows: its frame cut to its
    /// scroll viewport. Nil when it's scrolled entirely out of sight.
    private struct Placed {
        let entry: AutoSumEntry
        let rect: CGRect
    }

    /// The marquee in the overlay's own space. The overlay sits inside the
    /// safe area while the drag is measured across the whole pane (under the
    /// toolbar too), so the two differ by the toolbar's height.
    private var localMarquee: CGRect? {
        guard let marquee else { return nil }
        let origin = proxy.frame(in: .named(AutoSumSurfaceSpace.name)).origin
        return marquee.offsetBy(dx: -origin.x, dy: -origin.y)
    }

    private var placed: [Placed] {
        // A scroll view runs on under the toolbar; rows there are hidden by
        // it, so only the overlay's own (safe-area) bounds count as visible.
        let visible = CGRect(origin: .zero, size: proxy.size)
        return entries.compactMap { entry in
            let full = proxy[entry.bounds]
            var rect = full.intersection(visible)
            if let viewport = entry.viewport {
                rect = rect.intersection(proxy[viewport])
            }
            // Mostly out of sight counts as out of sight: a row with only its
            // bottom padding peeking from under the toolbar isn't one the
            // user can see they're selecting.
            guard !rect.isNull,
                  rect.width >= full.width / 2,
                  rect.height >= full.height / 2
            else { return nil }
            return Placed(entry: entry, rect: rect)
        }
    }

    /// The figures the current state selects, in on-screen order (top to
    /// bottom, then leading to trailing).
    private var selected: [Placed] {
        guard marquee != nil || caught != nil else { return [] }
        let pool = placed
        let hits: [Placed]
        if let marquee = localMarquee {
            // A real overlap, not a grazed edge: a marquee ending on the
            // hairline between two rows shouldn't take the next one.
            hits = pool.filter {
                let overlap = $0.rect.intersection(marquee)
                return !overlap.isNull && overlap.width >= 4 && overlap.height >= 4
            }
        } else if let caught {
            hits = pool.filter { caught.contains($0.entry.id) }
        } else {
            return []
        }
        // Only the figures that will actually count get highlighted — a card
        // total beside its own rows stays plain.
        let hasItems = hits.contains { $0.entry.tier == .item }
        return hits
            .filter { !hasItems || $0.entry.tier == .item }
            .sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
    }

    var body: some View {
        let selected = selected
        let result = AutoSumResult(figures: selected.map {
            (id: $0.entry.id, amount: $0.entry.amount, currency: $0.entry.currency, tier: $0.entry.tier)
        })
        let active = !entries.isEmpty

        ZStack(alignment: .topLeading) {
            if active {
                ForEach(Array(selected.enumerated()), id: \.offset) { _, item in
                    RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous)
                        .fill(Color.appPrimary.opacity(0.12))
                        .frame(width: item.rect.width + AppSpacing.sm, height: item.rect.height)
                        .offset(x: item.rect.minX - AppSpacing.xs, y: item.rect.minY)
                }
                .allowsHitTesting(false)

                if let marquee = localMarquee {
                    RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                        .fill(Color.appPrimary.opacity(0.08))
                        .overlay {
                            RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                                .stroke(Color.appPrimary.opacity(0.45), lineWidth: 1)
                        }
                        .frame(width: marquee.width, height: marquee.height)
                        .offset(x: marquee.minX, y: marquee.minY)
                        .allowsHitTesting(false)
                }

                if result.count > 0 {
                    AutoSumChip(result: result, onDismiss: { caught = nil })
                        .fixedSize()
                        .onGeometryChange(for: CGSize.self, of: { $0.size }) { chipSize = $0 }
                        .offset(chipOffset(selected: selected))
                        .transition(.opacity)
                }
            }
        }
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.12), value: result.count)
        .onChange(of: marqueeReleased) { _, released in
            guard released else { return }
            marqueeReleased = false
            let ids = Set(selected.map(\.entry.id))
            caught = ids.isEmpty ? nil : ids
            marquee = nil
        }
    }

    /// Below the selection's trailing edge — where the eye ends a drag — kept
    /// inside the pane. Flips above when there's no room below.
    private func chipOffset(selected: [Placed]) -> CGSize {
        let gap = AppSpacing.sm
        let anchor: CGRect = localMarquee ?? selected
            .map(\.rect)
            .reduce(CGRect.null) { $0.union($1) }
        guard !anchor.isNull else { return .zero }

        let bounds = CGRect(origin: .zero, size: proxy.size).insetBy(dx: AppSpacing.md, dy: AppSpacing.md)
        var x = anchor.maxX - chipSize.width
        var y = anchor.maxY + gap
        if y + chipSize.height > bounds.maxY {
            y = anchor.minY - gap - chipSize.height
        }
        x = min(max(x, bounds.minX), bounds.maxX - chipSize.width)
        y = min(max(y, bounds.minY), bounds.maxY - chipSize.height)
        return CGSize(width: x, height: y)
    }
}

// MARK: - Chip

/// The result of a drag-to-sum: how many figures, what they add up to, and
/// a copy action. Shares `UndoToast`'s floating-notice silhouette.
private struct AutoSumChip: View {
    let result: AutoSumResult
    let onDismiss: () -> Void

    @State private var copied = false

    private var parts: [MoneyFormat.MoneyParts] {
        result.totals.map { MoneyFormat.singleParts($0.amount, currency: $0.currency, fractionDigits: 2) }
    }

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Text("\(result.count) selected")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            MoneyAmountText(
                parts: parts,
                numeralFont: .appHeadlineSm,
                prefixFont: .appLabel
            )
            .lineLimit(1)

            Button(action: copy) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.appLabel)
                    .foregroundStyle(copied ? Color.appPrimary : Color.appOnSurfaceVariant)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("c", modifiers: .command)
            .help("Copy the total")
        }
        // Esc puts the result away.
        .background {
            Button("", action: onDismiss)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(Color.appSurfaceContainerHigh, in: Capsule())
        .overlay {
            Capsule()
                .stroke(Color.appOutlineVariant.opacity(0.5), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)
        .onChange(of: result) { _, _ in copied = false }
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(result.pasteboardText, forType: .string)
        copied = true
    }
}

#endif
