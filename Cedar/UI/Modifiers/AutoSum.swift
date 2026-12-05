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
// Transfers show up twice, once per account, and the legs cancel: summed
// naively, a list of transfers always reads "$0.00" (or, across currencies,
// "−CA$1,350 · +US$1,000"). So a drag over nothing but transfers totals what
// moved, each transfer once at its outgoing amount; in a mixed drag a
// transfer caught with both legs is left out (it changed nothing) and stays
// unhighlighted, while a lone leg counts like any other row.
//
// macOS only. On touch a drag is a scroll and a long-press is the row's
// action menu, so the gesture has no free slot there; the modifiers are inert.

enum AutoSumTier {
    /// A single figure: a transaction, an account balance, a category's spend.
    case item
    /// A rollup of figures that may also be on screen.
    case total
}

/// One figure a drag can catch, apart from where it sits.
struct AutoSumFigure: Equatable {
    let id: AnyHashable
    let amount: Decimal
    let currency: String
    var tier: AutoSumTier = .item
    /// Shared by the legs of one transfer (`Transaction.transferPairId`).
    var transferPair: AnyHashable? = nil
}

struct AutoSumEntry {
    let figure: AutoSumFigure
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
        tier: AutoSumTier = .item,
        transferPair: AnyHashable? = nil
    ) -> some View {
        // `transform…` appends rather than replacing, so a summable card
        // keeps the summable rows inside it.
        transformAnchorPreference(key: AutoSumKey.self, value: .bounds) { entries, bounds in
            entries.append(AutoSumEntry(
                figure: AutoSumFigure(
                    id: AnyHashable(id), amount: amount, currency: currency,
                    tier: tier, transferPair: transferPair
                ),
                bounds: bounds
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
    enum Kind: Equatable {
        /// The signed net of what was caught.
        case sum
        /// Only transfers were caught: how much moved, each transfer once.
        case transfers
    }

    /// One total per currency, in first-seen order. Currencies are never
    /// converted: a sum of CAD and USD rows reads "CA$… · US$…".
    let totals: [(currency: String, amount: Decimal)]
    /// Figures counted — or, for `.transfers`, transfers.
    let count: Int
    let kind: Kind
    /// The caught figures that went into the total — what gets highlighted.
    let countedIDs: Set<AnyHashable>

    static func == (lhs: AutoSumResult, rhs: AutoSumResult) -> Bool {
        lhs.count == rhs.count
            && lhs.kind == rhs.kind
            && lhs.countedIDs == rhs.countedIDs
            && lhs.totals.map(\.currency) == rhs.totals.map(\.currency)
            && lhs.totals.map(\.amount) == rhs.totals.map(\.amount)
    }

    /// `figures` in on-screen order; duplicates by id count once.
    init(figures: [AutoSumFigure]) {
        let hasItems = figures.contains { $0.tier == .item }
        var seen = Set<AnyHashable>()
        let caught = figures.filter {
            (!hasItems || $0.tier == .item) && seen.insert($0.id).inserted
        }

        var legsByPair: [AnyHashable: [AutoSumFigure]] = [:]
        var pairOrder: [AnyHashable] = []
        for figure in caught {
            guard let pair = figure.transferPair else { continue }
            if legsByPair[pair] == nil { pairOrder.append(pair) }
            legsByPair[pair, default: []].append(figure)
        }

        var counted: [(id: AnyHashable, amount: Decimal, currency: String)] = []
        var countedIDs = Set<AnyHashable>()
        let onlyTransfers = !caught.isEmpty && caught.allSatisfy { $0.transferPair != nil }

        if onlyTransfers {
            // One figure per transfer: its outgoing leg's size, in that leg's
            // currency (so a CAD→USD transfer reads as the CAD that left).
            for pair in pairOrder {
                let legs = legsByPair[pair] ?? []
                guard let leg = legs.first(where: { $0.amount < 0 }) ?? legs.first else { continue }
                counted.append((pair, abs(leg.amount), leg.currency))
                countedIDs.formUnion(legs.map(\.id))
            }
            self.kind = .transfers
        } else {
            for figure in caught {
                // Both legs caught: money moved between the user's own
                // accounts, which changes nothing a sum is asking about.
                if let pair = figure.transferPair, (legsByPair[pair]?.count ?? 0) > 1 { continue }
                counted.append((figure.id, figure.amount, figure.currency))
                countedIDs.insert(figure.id)
            }
            self.kind = .sum
        }

        var order: [String] = []
        var sums: [String: Decimal] = [:]
        for figure in counted {
            if sums[figure.currency] == nil { order.append(figure.currency) }
            sums[figure.currency, default: 0] += figure.amount
        }
        self.totals = order.map { ($0, sums[$0] ?? 0) }
        self.count = counted.count
        self.countedIDs = countedIDs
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
            hits = pool.filter { caught.contains($0.entry.figure.id) }
        } else {
            return []
        }
        return hits
            .sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
    }

    var body: some View {
        let selected = selected
        let result = AutoSumResult(figures: selected.map(\.entry.figure))
        // Only what went into the total gets highlighted — a card total beside
        // its own rows, or a transfer whose legs cancel, stays plain.
        let counted = selected.filter { result.countedIDs.contains($0.entry.figure.id) }
        let active = !entries.isEmpty

        ZStack(alignment: .topLeading) {
            if active {
                ForEach(Array(counted.enumerated()), id: \.offset) { _, item in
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
                        .offset(chipOffset(selected: counted))
                        .transition(.opacity)
                }
            }
        }
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.12), value: result.count)
        .onChange(of: marqueeReleased) { _, released in
            guard released else { return }
            marqueeReleased = false
            let ids = Set(selected.map(\.entry.figure.id))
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

    private var label: String {
        switch result.kind {
        case .sum: "\(result.count) selected"
        case .transfers: result.count == 1 ? "1 transfer" : "\(result.count) transfers"
        }
    }

    private var parts: [MoneyFormat.MoneyParts] {
        result.totals.map { MoneyFormat.singleParts($0.amount, currency: $0.currency, fractionDigits: 2) }
    }

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Text(label)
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
