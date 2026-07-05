import SwiftUI

// MARK: - AppCalendar
// In-house month calendar used in form date pickers. Replaces the native
// .graphical DatePicker — which respects the system accent color and
// ignores most of our typography. This component is fully styled in our
// design tokens: Cormorant month label, Inter label-row weekday glyphs,
// primary-coloured circle on the selected day, hairline ring on today.

struct AppCalendar: View {
    @Binding var selection: Date
    @State private var monthAnchor: Date

    private let calendar = Calendar.current

    init(selection: Binding<Date>) {
        self._selection = selection
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: selection.wrappedValue)
        let firstOfMonth = cal.date(from: comps) ?? cal.startOfDay(for: Date())
        self._monthAnchor = State(initialValue: firstOfMonth)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            header
            weekdayRow
            dateGrid
        }
        .padding(AppSpacing.md)
        .frame(width: 280)
        .background(Color.appSurfaceContainerLowest)
        // Every AppCalendar is presented from a `.popover`. Compact iPhone
        // presentations adapt popovers to full sheets by default — a 280pt
        // calendar in a full-screen sheet-over-sheet — so keep the anchored
        // popover there too.
        .presentationCompactAdaptation(.popover)
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Text(monthAnchor.formatted(.dateTime.month(.wide).year()))
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appOnSurface)

            Spacer()

            chevronButton(systemName: "chevron.left") { stepMonth(-1) }
            chevronButton(systemName: "chevron.right") { stepMonth(1) }
        }
    }

    private func chevronButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Weekday row

    private let weekdaySymbols = ["S", "M", "T", "W", "T", "F", "S"]

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Date grid

    private var dateGrid: some View {
        let days = generateDays()
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7),
            spacing: AppSpacing.xs
        ) {
            ForEach(days) { day in
                dayCell(day)
            }
        }
    }

    private func dayCell(_ day: DayCell) -> some View {
        let isSelected = calendar.isDate(day.date, inSameDayAs: selection)
        let isToday = calendar.isDateInToday(day.date)

        return Button {
            selection = day.date
        } label: {
            Text("\(calendar.component(.day, from: day.date))")
                .font(.appBody)
                .foregroundStyle(textColor(isInMonth: day.isInMonth, isSelected: isSelected))
                .frame(width: 32, height: 32)
                .background(
                    Circle()
                        .fill(isSelected ? Color.appPrimary : Color.clear)
                )
                .overlay(
                    Circle()
                        .stroke(
                            (isToday && !isSelected) ? Color.appOnSurfaceVariant.opacity(0.4) : Color.clear,
                            lineWidth: 1
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func textColor(isInMonth: Bool, isSelected: Bool) -> Color {
        if isSelected { return .appOnPrimary }
        if !isInMonth { return .appOnSurfaceVariant.opacity(0.3) }
        return .appOnSurface
    }

    // MARK: - Day generation
    // 6-row grid starting on the Sunday on or before the 1st of the month.

    private struct DayCell: Identifiable {
        let id: Date
        let date: Date
        let isInMonth: Bool
    }

    private func generateDays() -> [DayCell] {
        let firstOfMonth = monthAnchor
        let weekday = calendar.component(.weekday, from: firstOfMonth) // 1 = Sunday
        let startOfGrid = calendar.date(byAdding: .day, value: -(weekday - 1), to: firstOfMonth) ?? firstOfMonth

        return (0..<42).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: startOfGrid) else { return nil }
            let inMonth = calendar.isDate(date, equalTo: firstOfMonth, toGranularity: .month)
            return DayCell(id: date, date: date, isInMonth: inMonth)
        }
    }

    private func stepMonth(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: monthAnchor) {
            withAnimation(.easeInOut(duration: 0.15)) {
                monthAnchor = next
            }
        }
    }
}

// MARK: - Preview

#Preview("AppCalendar") {
    struct Demo: View {
        @State private var date = Date()
        var body: some View {
            AppCalendar(selection: $date)
                .padding(AppSpacing.xl)
                .background(Color.appSurface)
        }
    }
    return Demo()
}
