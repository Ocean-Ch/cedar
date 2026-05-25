import SwiftUI

// MARK: - HeroAmountField
// The "this is the headline number for this form" treatment — big serif
// digits in primary green with a $ prefix. Used by NewTransaction (the
// transaction amount) and New/EditAccount (the initial / current balance).
//
// Two prefix styles encode where the amount lives:
//   • `.ghost` — same display size as the digits, very faded. Reads as
//     ambient context. Used when the amount IS the form's center of
//     gravity (NewTransaction).
//   • `.badge` — smaller, stronger color. Reads as a label on a one-time
//     declaration. Used inside tinted-card wrappers (New/EditAccount).
//
// `Mode` picks editable vs read-only; the editable case also shares the
// sanitizer so every amount input enforces the same numeric grammar.

struct HeroAmountField: View {

    enum PrefixStyle {
        case ghost
        case badge
    }

    enum Mode {
        case editable(text: Binding<String>, placeholder: String = "0.00")
        case readOnly(formatted: String)
    }

    let mode: Mode
    var prefixStyle: PrefixStyle = .ghost

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
            prefix
            valueView
        }
    }

    @ViewBuilder
    private var prefix: some View {
        switch prefixStyle {
        case .ghost:
            Text("$")
                .font(.appDisplayLg)
                .foregroundStyle(Color.appPrimary.opacity(0.35))
        case .badge:
            Text("$")
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimaryContainer.opacity(0.8))
        }
    }

    @ViewBuilder
    private var valueView: some View {
        switch mode {
        case .editable(let text, let placeholder):
            TextField(placeholder, text: text)
                .font(.appDisplayLg)
                .foregroundStyle(Color.appPrimary)
                .textFieldStyle(.plain)
                .onChange(of: text.wrappedValue) { _, newValue in
                    let sanitized = HeroAmountField.sanitize(newValue)
                    if sanitized != newValue { text.wrappedValue = sanitized }
                }
        case .readOnly(let formatted):
            Text(formatted)
                .font(.appDisplayLg)
                .foregroundStyle(Color.appPrimary)
        }
    }

    // MARK: - Sanitizer

    /// Strips non-numeric input, accepts a single decimal point, and caps the
    /// fractional component at 2 digits. Comma is normalized to period so
    /// locales that paste 12,34 still land on 12.34. Shared by every modal
    /// form that takes a monetary amount.
    static func sanitize(_ raw: String) -> String {
        var seenDot = false
        var afterDot = 0
        var out = ""
        for ch in raw {
            if ch.isNumber {
                if seenDot {
                    if afterDot < 2 {
                        out.append(ch)
                        afterDot += 1
                    }
                } else {
                    out.append(ch)
                }
            } else if (ch == "." || ch == ",") && !seenDot {
                seenDot = true
                out.append(".")
            }
        }
        return out
    }
}

// MARK: - Preview

#Preview("HeroAmountField") {
    @Previewable @State var amount: String = ""

    VStack(alignment: .leading, spacing: AppSpacing.xxl) {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Editable — ghost prefix")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HeroAmountField(mode: .editable(text: $amount), prefixStyle: .ghost)
        }

        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Editable — badge prefix")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HeroAmountField(mode: .editable(text: $amount), prefixStyle: .badge)
        }

        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Read-only — badge prefix")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HeroAmountField(mode: .readOnly(formatted: "43,127.32"), prefixStyle: .badge)
        }
    }
    .padding(AppSpacing.xl)
    .frame(width: 420)
    .background(Color.appSurfaceContainerLowest)
}
