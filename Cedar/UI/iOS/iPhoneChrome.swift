#if os(iOS)
import SwiftUI
import UIKit

// MARK: - iPhoneChrome
// Paints the system bars in Cedar's palette. Out of the box, UIKit gives the
// navigation bar and tab bar a translucent system material with a hairline —
// chrome that ignores the app's theme and reads as a different product from
// the surface beneath it. Cedar's rule is "tone does the work, lines are
// forbidden", so both bars take the flat `surface` tone, drop their
// separators, and the large navigation title is set in the same Cormorant
// serif the page titles use on macOS.
//
// UIKit appearance proxies only affect bars created *after* they're set, so
// `apply()` runs before the shell's first render and again on every theme
// change; the shell re-identifies its TabView on theme change so the bars
// are rebuilt with the new palette.

enum iPhoneChrome {

    @MainActor
    static func apply() {
        let surface = UIColor(Color.appSurface)
        let onSurface = UIColor(Color.appOnSurface)
        let onSurfaceVariant = UIColor(Color.appOnSurfaceVariant)
        let primary = UIColor(Color.appPrimary)

        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: serif(size: 22),
            .foregroundColor: onSurface,
        ]
        let largeTitleAttributes: [NSAttributedString.Key: Any] = [
            .font: serif(size: 38),
            .foregroundColor: onSurface,
        ]

        if #available(iOS 26, *) {
            // iOS 26 draws both bars as Liquid Glass over the page — the
            // glass takes its tone from Cedar's surface beneath it, so the
            // bars already read as part of the app. Only the type is ours.
            // (An opaque UINavigationBarAppearance here suppresses the
            // large title entirely on 26, so it stays on the legacy path.)
            UINavigationBar.appearance().titleTextAttributes = titleAttributes
            UINavigationBar.appearance().largeTitleTextAttributes = largeTitleAttributes
            UINavigationBar.appearance().tintColor = primary
            UITabBar.appearance().tintColor = primary
            UITabBar.appearance().unselectedItemTintColor = onSurfaceVariant
            return
        }

        // ── Navigation bar (iOS 18): opaque surface tone, no hairline.
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = surface
        nav.shadowColor = .clear
        nav.titleTextAttributes = titleAttributes
        nav.largeTitleTextAttributes = largeTitleAttributes
        // Back button: chevron only. The previous screen's title beside it
        // is desktop-style breadcrumbing the phone doesn't need.
        let back = UIBarButtonItemAppearance(style: .plain)
        back.normal.titleTextAttributes = [.foregroundColor: UIColor.clear]
        back.highlighted.titleTextAttributes = [.foregroundColor: UIColor.clear]
        nav.backButtonAppearance = back
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().tintColor = primary

        // ── Tab bar (iOS 18)
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = surface
        tab.shadowColor = .clear
        for item in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            item.normal.iconColor = onSurfaceVariant
            item.normal.titleTextAttributes = [.foregroundColor: onSurfaceVariant]
            item.selected.iconColor = primary
            item.selected.titleTextAttributes = [.foregroundColor: primary]
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
        UITabBar.appearance().tintColor = primary
    }

    private static func serif(size: CGFloat) -> UIFont {
        UIFont(name: FontName.cormorantRegular, size: size)
            ?? UIFont.systemFont(ofSize: size, weight: .regular)
    }
}

// MARK: - Page layout tokens
// The phone's page grid: one margin, used by every iPhone screen so content
// edges line up across tabs. Sections are separated by whitespace and tonal
// shifts, never by nesting a card inside the page margin — that double
// inset is what left the July prototype with a chart 300pt wide on a 393pt
// screen.

enum iPhoneLayout {
    /// Horizontal page margin.
    static let margin: CGFloat = AppSpacing.md + AppSpacing.xs   // 20pt
    /// Vertical rhythm between sections.
    static let sectionGap: CGFloat = AppSpacing.xl
}

// MARK: - Section title
// Serif sub-heading with an optional trailing accessory (a caption, a
// "See all" link). Same silhouette on every tab.

struct iPhoneSectionTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)
            Spacer(minLength: AppSpacing.md)
            trailing()
        }
    }
}

/// Quiet trailing link for a section title — "See all", "Budgets" — that
/// hands off to another tab or a pushed screen.
struct iPhoneSectionLink: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Text(label)
                    .appLabelStyle()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(Color.appOnSurfaceVariant)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Row group
// Rounded tonal container for a run of rows (accounts, recent activity,
// settings). Rows are separated by nothing but their own padding; the
// container's tone against `surface` is the only sectioning.

struct iPhoneRowGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}

/// The face of a disclosure row — icon, label, optional value, chevron.
/// Wrap it in a `NavigationLink` to push, or use `iPhoneDisclosureRow` for
/// an action. (A Button inside a NavigationLink would swallow the tap.)
struct iPhoneDisclosureLabel: View {
    let icon: String
    let label: String
    var value: String? = nil

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: icon)
                .imageScale(.medium)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .frame(width: 24)
            Text(label)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
            Spacer(minLength: AppSpacing.sm)
            if let value {
                Text(value)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .monospacedDigit()
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .contentShape(Rectangle())
    }
}

/// A single disclosure row inside an `iPhoneRowGroup` that fires an action.
/// Used for the quiet rows (Rules, Connect your bank, Restore Defaults) that
/// would be pills or cards on the desktop.
struct iPhoneDisclosureRow: View {
    let icon: String
    let label: String
    var value: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            iPhoneDisclosureLabel(icon: icon, label: label, value: value)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Scroll edge
// iOS 26 dims and clips content as it scrolls under the bar (the "hard"
// scroll-edge effect) — a dark plate behind the status bar that reads as
// chrome from another product, and a hero figure sliced in half mid-scroll.
// The soft style fades content into the page's own surface tone instead.

struct iPhoneSoftEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

extension View {
    func iPhoneSoftEdge() -> some View { modifier(iPhoneSoftEdgeModifier()) }
}
#endif

#if os(iOS)
// MARK: - List row chrome
// A `List` is the only way to get swipe actions, so the ledgers are Lists.
// This modifier makes a List row look like an `iPhoneRowGroup` row sitting at
// the page margin: no separator, a rounded tonal background inset from the
// screen edges, and the row content inset within it.

/// Where a row sits in its panel — decides which corners round, so a run of
/// List rows reads as one surface.
enum iPhoneRowPosition {
    case only, first, middle, last

    init(index: Int, count: Int) {
        switch (index == 0, index == count - 1) {
        case (true, true):   self = .only
        case (true, false):  self = .first
        case (false, true):  self = .last
        case (false, false): self = .middle
        }
    }

    var topRadius: CGFloat { self == .only || self == .first ? AppRadius.xl : 0 }
    var bottomRadius: CGFloat { self == .only || self == .last ? AppRadius.xl : 0 }
}

struct iPhoneListRowChrome: ViewModifier {
    var position: iPhoneRowPosition = .only

    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(
                top: 0,
                leading: iPhoneLayout.margin + AppSpacing.md,
                bottom: 0,
                trailing: iPhoneLayout.margin + AppSpacing.md
            ))
            .listRowSeparator(.hidden)
            .listRowBackground(
                UnevenRoundedRectangle(
                    topLeadingRadius: position.topRadius,
                    bottomLeadingRadius: position.bottomRadius,
                    bottomTrailingRadius: position.bottomRadius,
                    topTrailingRadius: position.topRadius
                )
                .fill(Color.appSurfaceContainerLowest)
                .padding(.horizontal, iPhoneLayout.margin)
            )
    }
}

/// A non-row List section (header, controls, spinner): transparent, at the
/// page margin.
struct iPhoneListSectionChrome: ViewModifier {
    var bottom: CGFloat = AppSpacing.sm
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 0, leading: iPhoneLayout.margin, bottom: bottom, trailing: iPhoneLayout.margin))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

extension View {
    func iPhoneListRow(_ position: iPhoneRowPosition = .only) -> some View {
        modifier(iPhoneListRowChrome(position: position))
    }
    func iPhoneListSection(bottom: CGFloat = AppSpacing.sm) -> some View {
        modifier(iPhoneListSectionChrome(bottom: bottom))
    }
}
#endif
