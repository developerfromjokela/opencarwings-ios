//
//  CalendarPickerView.swift
//  OpenCARWINGS
//
//  Created by Ruben Mkrtumyan on 30.10.2026.
//

import SwiftUI

struct CalendarPickerView: View {
    @Binding var selectedDate: Date
    @Binding var selectedFilter: LocationProbeViewModel.ProbeFilter
    var onDateChanged: () -> Void

    @State private var displayedMonth: Date = Date()
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(spacing: 16) {

            // MARK: - Native SwiftUI Segmented Picker with Liquid Glass Integration
            Picker("Mode", selection: $selectedFilter) {
                ForEach(LocationProbeViewModel.ProbeFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedFilter) { _ in
                onDateChanged()
            }
            .padding(.horizontal, 2)

            Divider()

            // MARK: - Month & Year Navigation Header
            HStack {
                Button {
                    adjustMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .padding(10)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Spacer()

                Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                    .font(.headline.weight(.semibold))

                Spacer()

                Button {
                    adjustMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .padding(10)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            // MARK: - Day Grid Header (Mon - Sun)
            let daysOfWeek = calendar.shortStandaloneWeekdaySymbols
            HStack(spacing: 0) {
                ForEach(reorderedDaysOfWeek(daysOfWeek), id: \.self) { daySymbol in
                    Text(daySymbol)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            // MARK: - Days Grid Matrix
            let daysInMonth = generateDaysInMonth(for: displayedMonth)
            
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
                ForEach(Array(daysInMonth.enumerated()), id: \.offset) { _, date in
                    if let date = date {
                        let isSelected = isDateSelected(date)
                        
                        Button {
                            selectedDate = date
                            onDateChanged()
                        } label: {
                            Text("\(calendar.component(.day, from: date))")
                                .font(.subheadline.weight(isSelected ? .bold : .regular))
                                .frame(width: 36, height: 36)
                                .background(
                                    Group {
                                        if isSelected {
                                            Circle().fill(.blue)
                                        } else {
                                            Color.clear
                                        }
                                    }
                                )
                                .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear
                            .frame(width: 36, height: 36)
                    }
                }
            }
            
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private func isDateSelected(_ date: Date) -> Bool {
        switch selectedFilter {
        case .singleDay:
            return calendar.isDate(date, inSameDayAs: selectedDate)
        case .singleWeek:
            guard let weekInterval = calendar.dateInterval(of: .weekOfYear, for: selectedDate) else {
                return calendar.isDate(date, inSameDayAs: selectedDate)
            }
            return date >= weekInterval.start && date < weekInterval.end
        case .singleMonth:
            return calendar.isDate(date, equalTo: selectedDate, toGranularity: .month)
        }
    }

    private func adjustMonth(by value: Int) {
        if let newMonth = calendar.date(byAdding: .month, value: value, to: displayedMonth) {
            displayedMonth = newMonth
        }
    }

    private func generateDaysInMonth(for date: Date) -> [Date?] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: date),
              let monthFirstWeek = calendar.dateInterval(of: .weekOfMonth, for: monthInterval.start) else {
            return []
        }

        let startDay = monthFirstWeek.start
        var days: [Date?] = []
        var current = startDay

        for _ in 0..<42 {
            if calendar.isDate(current, equalTo: monthInterval.start, toGranularity: .month) ||
               days.count < 35 {
                if calendar.isDate(current, equalTo: monthInterval.start, toGranularity: .month) {
                    days.append(current)
                } else {
                    days.append(nil)
                }
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = nextDay
        }
        return days
    }

    private func reorderedDaysOfWeek(_ symbols: [String]) -> [String] {
        var adjusted = symbols
        let sunday = adjusted.removeFirst()
        adjusted.append(sunday)
        return adjusted.map { String($0.prefix(2)) }
    }
}
