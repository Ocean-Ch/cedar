import SwiftUI

// MARK: - HeroAmountField
// The "this is the headline number for this form" treatment — big serif
// digits in primary green with a faded ghost $ prefix sized like the
// digits themselves. Used by NewTransaction (transaction amount) and
// New/EditAccount (initial / current balance). Two modes: editable (with
// the shared sanitizer wired in automatically) and readOnly (pre-formatted
// string).

struct HeroAmountField: View {

    enum Mode {
        case editable(text: Binding<String>, placeholder: String = "0.00")
        case readOnly(formatted: String)
    }

    let mode: Mode
    /// ISO code of the amount's currency; its symbol leads the digits.
    /// Nil keeps "$".
    var currencyCode: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
            Text(Self.symbol(for: currencyCode))
                .font(.appDisplayMd)
                .foregroundStyle(Color.appPrimary.opacity(0.35))
            valueView
        }
    }

    @ViewBuilder
    private var valueView: some View {
        switch mode {
        case .editable(let text, let placeholder):
            TextField(placeholder, text: text)
                .font(.appDisplayMd)
                .foregroundStyle(Color.appPrimary)
                .textFieldStyle(.plain)
                // Money in, digits out — the sanitizer already rejects
                // everything else, so give touch users the matching keyboard.
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .onChange(of: text.wrappedValue) { _, newValue in
                    let sanitized = HeroAmountField.sanitize(newValue)
                    if sanitized != newValue { text.wrappedValue = sanitized }
                }
        case .readOnly(let formatted):
            Text(formatted)
                .font(.appDisplayMd)
                .foregroundStyle(Color.appPrimary)
        }
    }

    /// The narrow symbol for a currency — "$" for USD or CAD, "€", "£" —
    /// without the digits a formatted zero carries.
    static func symbol(for code: String?) -> String {
        guard let code else { return "$" }
        let sample = Decimal(0).formatted(.currency(code: code).presentation(.narrow))
        let symbol = sample.filter { !$0.isNumber && $0 != "." && $0 != "," && !$0.isWhitespace }
        return symbol.isEmpty ? code : symbol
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
            Text("Editable")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HeroAmountField(mode: .editable(text: $amount))
        }

        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Read-only")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HeroAmountField(mode: .readOnly(formatted: "43,127.32"))
        }
    }
    .padding(AppSpacing.xl)
    .frame(width: 420)
    .background(Color.appSurfaceContainerLowest)
}
