import SwiftUI

// MARK: - FormSheet
// Shared chrome for every modal form sheet in Cedar (NewTransaction,
// NewAccount, NewCategory, EditAccount, …). Owns *only* the things that
// must be identical across forms: sizing presets, background + clip, header
// silhouette (serif title + close button + ⎋ shortcut), footer silhouette
// (optional destructive + optional inline error + Cancel + primary commit
// AppButton + top hairline), and the `didSave → dismiss` lifecycle.
//
// The body slot is intentionally a free `@ViewBuilder` — forms compose
// `FormField`s, pickers, hero amounts, disclosure panels, or large picker
// surfaces (icon grid, color swatches) without the shell dictating layout.
// See `docs/product.md` for the button vocabulary the footer encodes.

struct FormSheet<Content: View>: View {

    // MARK: Size presets

    enum Size {
        case compact    // small forms (e.g. NewCategory)
        case standard   // typical forms (e.g. NewAccount)
        case tall       // dense forms (e.g. NewTransaction)
        case custom(width: CGFloat, height: CGFloat)

        fileprivate var frame: (minWidth: CGFloat, idealWidth: CGFloat, minHeight: CGFloat, idealHeight: CGFloat) {
            switch self {
            case .compact:  return (520, 560, 480, 520)
            case .standard: return (620, 680, 560, 620)
            case .tall:     return (620, 660, 640, 720)
            case .custom(let w, let h): return (w, w, h, h)
            }
        }
    }

    // MARK: Inputs

    let title: String
    var size: Size = .standard
    var isSaving: Bool = false
    var errorMessage: String? = nil
    let primaryLabel: String
    let primaryAction: () -> Void
    /// Optional destructive action (e.g. "Delete Account") rendered on the
    /// far left of the footer, well clear of the primary commit button.
    var destructive: DestructiveAction? = nil
    /// The form's "save committed" flag from its viewmodel. Flipping true
    /// dismisses the sheet — the shell owns this lifecycle so individual
    /// forms don't each re-implement an `.onChange`.
    let didSave: Bool
    var scrollable: Bool = true
    /// macOS makes a sheet's first text field key on open and selects all
    /// its text — a solid highlight across an amount the user only came to
    /// look at. Edit forms pass `false` to open with nothing selected; new
    /// forms keep it, so the caret waits in the empty first field.
    var startsFocused: Bool = true
    @ViewBuilder let content: () -> Content

    struct DestructiveAction {
        let label: String
        let action: () -> Void
    }

    @Environment(\.dismiss) private var dismiss

    // MARK: Body

    var body: some View {
        #if os(macOS)
        desktopBody
        #else
        phoneBody
        #endif
    }

    // MARK: macOS — sized modal with in-content header and footer

    #if os(macOS)
    private var desktopBody: some View {
        VStack(spacing: 0) {
            header
            bodySlot
            footer
        }
        // Size presets keep desktop modals aligned with the design reference.
        .frame(
            minWidth: size.frame.minWidth,
            idealWidth: size.frame.idealWidth,
            minHeight: size.frame.minHeight,
            idealHeight: size.frame.idealHeight
        )
        .background(Color.appSurfaceContainerLowest)
        // Host sits above the ScrollView (which clips its content) so the
        // floating picker panels can render over subsequent rows without
        // pushing them or getting chopped at the scroll bounds. Applied
        // here so every modal form inherits it.
        .floatingPickerOverlayHost()
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .background {
            if !startsFocused { InitialFocusResigner() }
        }
        .onChange(of: didSave) { _, saved in
            if saved { dismiss() }
        }
    }
    #endif

    // MARK: iOS — sheet with a navigation bar
    // The phone convention: title in the bar, Cancel leading, the commit
    // trailing. The footer's destructive action becomes a red row at the
    // end of the form; an error shows above the content.

    #if os(iOS)
    private var phoneBody: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let errorMessage {
                    HStack(spacing: AppSpacing.xs) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .imageScale(.small)
                        Text(errorMessage)
                            .font(.appBody)
                            .lineLimit(3)
                    }
                    .foregroundStyle(Color.appError)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.vertical, AppSpacing.sm)
                    .transition(.opacity)
                }
                phoneBodySlot
            }
            .background(Color.appSurface)
            .floatingPickerOverlayHost()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .font(.appBody)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : phonePrimaryLabel, action: primaryAction)
                        .font(.appTitle)
                        .disabled(isSaving)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: errorMessage)
        }
        .tint(Color.appPrimary)
        .onChange(of: didSave) { _, saved in
            if saved { dismiss() }
        }
    }

    /// "Save Transaction" / "Save Changes" become "Save" in the bar — the
    /// title already says what is being saved, and the bar has no room for
    /// both. Other verbs ("Link Accounts") keep their label.
    private var phonePrimaryLabel: String {
        primaryLabel.hasPrefix("Save") ? "Save" : primaryLabel
    }

    @ViewBuilder
    private var phoneBodySlot: some View {
        let inner = VStack(alignment: .leading, spacing: AppSpacing.xl) {
            content()
            if let destructive {
                Button(role: .destructive, action: destructive.action) {
                    Text(destructive.label)
                        .font(.appBody)
                        .foregroundStyle(Color.appError)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AppSpacing.md)
                        .background(Color.appSurfaceContainerLowest)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.lg)

        if scrollable {
            ScrollView { inner }
                .scrollDismissesKeyboard(.interactively)
        } else {
            inner.frame(maxHeight: .infinity, alignment: .top)
        }
    }
    #endif

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            // A sheet title names the task; it isn't a page heading.
            Text(title)
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appOnSurface)

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .imageScale(.medium)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.top, AppSpacing.lg)
        .padding(.bottom, AppSpacing.md)
    }

    // MARK: Body slot

    @ViewBuilder
    private var bodySlot: some View {
        if scrollable {
            ScrollView {
                content()
                    .padding(.horizontal, AppSpacing.xl)
                    .padding(.vertical, AppSpacing.lg)
            }
        } else {
            content()
                .padding(.horizontal, AppSpacing.xl)
                .padding(.vertical, AppSpacing.lg)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: AppSpacing.md) {
            if let destructive {
                Button(destructive.label, action: destructive.action)
                    .font(.appBody)
                    .foregroundStyle(Color.appError)
                    .buttonStyle(.plain)
            }

            if let errorMessage {
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(Color.appError)
                    Text(errorMessage)
                        .font(.appBody)
                        .foregroundStyle(Color.appError)
                        .lineLimit(2)
                }
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }

            Spacer(minLength: 0)

            Button("Cancel") {
                dismiss()
            }
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .buttonStyle(.plain)

            AppButton(
                label: isSaving ? "Saving..." : primaryLabel,
                variant: .primary,
                action: primaryAction
            )
            .disabled(isSaving)
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.vertical, AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.3))
                .frame(height: 1)
        }
        .animation(.easeInOut(duration: 0.2), value: errorMessage)
    }
}

// MARK: - Preview

#Preview("FormSheet") {
    FormSheet(
        title: "New Example",
        size: .standard,
        isSaving: false,
        errorMessage: nil,
        primaryLabel: "Save Example",
        primaryAction: {},
        didSave: false
    ) {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            FormField(label: "Name") {
                TextField("e.g. Personal Checking", text: .constant(""))
                    .font(.appBody)
                    .textFieldStyle(.plain)
            }
            FormField(label: "Currency", isInteractive: true) {
                HStack {
                    Text("USD — Dollar").font(.appBody)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
        }
    }
}

#if os(macOS)
import AppKit

/// Clears the automatic first responder when its window first becomes key,
/// so an edit sheet opens without a text field's contents selected.
private struct InitialFocusResigner: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ResignerView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ResignerView: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, observer == nil else { return }
            if window.isKeyWindow {
                DispatchQueue.main.async { window.makeFirstResponder(nil) }
            }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                window.makeFirstResponder(nil)
                if let observer = self?.observer {
                    NotificationCenter.default.removeObserver(observer)
                }
            }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil, let observer {
                NotificationCenter.default.removeObserver(observer)
                self.observer = nil
            }
        }
    }
}
#endif
