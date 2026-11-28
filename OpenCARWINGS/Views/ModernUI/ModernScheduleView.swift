//
//  ModernScheduleView.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 23.11.2026.
//

import SwiftUI
import Charts
import RestAPI
import Get

// MARK: - Schedule maths

enum TimerSchedule {
    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    // Server keeps timer times and weekdays in UTC
    static func occurrences(_ t: CommandTimerSetting, from start: Date, until end: Date) -> [Date] {
        guard let parsed = DateUtils.parseTimerTimeString(t.time, TimeZone(identifier: "UTC")!) else { return [] }
        let hm = utc.dateComponents([.hour, .minute], from: parsed)
        let hour = hm.hour ?? 0
        let minute = hm.minute ?? 0

        if t.timerType == 0 {
            guard let day = NaiveDateUtils.naiveDateToSystemDate(t.date, utc),
                  let at = utc.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return [] }
            return (at >= start && at < end) ? [at] : []
        }

        var out: [Date] = []
        let first = utc.startOfDay(for: start)
        for i in 0..<400 {
            guard let day = utc.date(byAdding: .day, value: i, to: first), day < end else { break }
            guard runs(t, utcWeekday: utc.component(.weekday, from: day)),
                  let at = utc.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  at >= start, at < end else { continue }
            out.append(at)
        }
        return out
    }

    static func runs(_ t: CommandTimerSetting, utcWeekday: Int) -> Bool {
        switch utcWeekday {
        case 1: return t.isWeekdaySun == true
        case 2: return t.isWeekdayMon == true
        case 3: return t.isWeekdayTue == true
        case 4: return t.isWeekdayWed == true
        case 5: return t.isWeekdayThu == true
        case 6: return t.isWeekdayFri == true
        case 7: return t.isWeekdaySat == true
        default: return false
        }
    }

    static func nextRun(_ t: CommandTimerSetting, after now: Date = Date()) -> Date? {
        guard t.isEnabled == true else { return nil }
        return occurrences(t, from: now, until: now.addingTimeInterval(8 * 86400)).first
    }

    static func localWeekdays(_ t: CommandTimerSetting) -> Set<Int> {
        let now = Date()
        let runs = occurrences(t, from: now, until: now.addingTimeInterval(7 * 86400))
        return Set(runs.map { Calendar.current.component(.weekday, from: $0) })
    }
}

struct TimerCommandStyle {
    let icon: String
    let title: LocalizedStringKey
    let color: Color

    static func of(_ command: Int?) -> TimerCommandStyle {
        switch command {
        case 1: return .init(icon: "arrow.clockwise", title: "Refresh data", color: ModernTheme.series[0])
        case 2: return .init(icon: "bolt.fill", title: "Charge start", color: ModernTheme.series[2])
        case 3: return .init(icon: "fan", title: "A/C on", color: ModernTheme.series[1])
        case 4: return .init(icon: "power", title: "A/C off", color: ModernTheme.series[4])
        case 5: return .init(icon: "gearshape", title: "Read configuration", color: ModernTheme.series[6])
        default: return .init(icon: "timer", title: "Command", color: ModernTheme.secondary)
        }
    }

    static func name(_ command: Int?) -> String {
        switch command {
        case 1: return NSLocalizedString("Refresh data", comment: "Timer command")
        case 2: return NSLocalizedString("Charge start", comment: "Timer command")
        case 3: return NSLocalizedString("A/C on", comment: "Timer command")
        case 4: return NSLocalizedString("A/C off", comment: "Timer command")
        case 5: return NSLocalizedString("Read configuration", comment: "Timer command")
        default: return NSLocalizedString("Command", comment: "Timer command, unknown type")
        }
    }
}

// MARK: - View

struct ModernScheduleView: View {
    @Binding var token: String
    @Binding var refreshToken: String
    @Binding var serverUrl: String
    @Binding var car: RestAPI.Car?
    var sendCommand: SendCommand? = nil

    @State private var timers: [CommandTimerSetting] = []
    @State private var loaded = false
    @State private var busyIDs: Set<Int> = []
    @State private var errorMsg: String? = nil
    @State private var pendingDelete: CommandTimerSetting? = nil
    @State private var now = Date()

    private let ticker = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var session: SessionBindings {
        SessionBindings(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car)
    }

    private var repeating: [CommandTimerSetting] {
        timers.filter { $0.timerType == 1 }.sorted { sortKey($0) < sortKey($1) }
    }

    private var oneTime: [CommandTimerSetting] {
        timers.filter { $0.timerType != 1 }.sorted { sortKey($0) < sortKey($1) }
    }

    private func sortKey(_ t: CommandTimerSetting) -> Date {
        TimerSchedule.nextRun(t, after: now) ?? .distantFuture
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !loaded && timers.isEmpty {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 80)
                } else {
                    nextUpCard
                    if !timers.isEmpty {
                        weekSection
                        agendaSection
                    }
                    if !repeating.isEmpty { timerList("Repeating", repeating) }
                    if !oneTime.isEmpty { timerList("One-time", oneTime) }
                    templatesSection
                    Text("Timers run on the OpenCARWINGS server, so they work even when this app is closed. Times are shown in your local time zone.")
                        .font(.caption2)
                        .foregroundStyle(ModernTheme.tertiary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(ModernTheme.background.ignoresSafeArea())
        .navigationTitle(Text("Schedule"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            NavigationLink {
                TimerEditView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car, timer: nil)
            } label: {
                Image(systemName: "plus")
            }
        }
        .refreshable { await load() }
        .onAppear { Task { await load() } }
        .onReceive(ticker) { now = $0 }
        .alert(errorMsg ?? "", isPresented: Binding(get: { errorMsg != nil }, set: { if !$0 { errorMsg = nil } })) {}
        .confirmationDialog(NSLocalizedString("Delete this timer?", comment: "Confirmation before deleting a timer"),
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let t = pendingDelete { Task { await delete(t) } }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    // MARK: Next up

    private var upcoming: [(timer: CommandTimerSetting, at: Date)] {
        let end = now.addingTimeInterval(7 * 86400)
        var out: [(timer: CommandTimerSetting, at: Date)] = []
        for t in timers where t.isEnabled == true {
            for at in TimerSchedule.occurrences(t, from: now, until: end) {
                out.append((timer: t, at: at))
            }
        }
        return out.sorted { $0.at < $1.at }
    }

    @ViewBuilder
    private var nextUpCard: some View {
        if let next = upcoming.first {
            let style = TimerCommandStyle.of(next.timer.commandType)
            ModernCard {
                HStack(alignment: .center, spacing: 16) {
                    Image(systemName: style.icon)
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(style.color)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(style.color.opacity(0.16)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Next up").font(.caption).foregroundStyle(ModernTheme.secondary)
                        Text(next.timer.name).font(.headline)
                        Text(next.at.formatted(.dateTime.weekday(.wide).hour().minute()))
                            .font(.subheadline)
                            .foregroundStyle(ModernTheme.secondary)
                    }
                    Spacer()
                    Text(countdown(to: next.at))
                        .font(.system(size: 22, weight: .light, design: .rounded))
                        .monospacedDigit()
                }
            }
        } else {
            ModernCard {
                HStack(spacing: 16) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 28, weight: .ultraLight))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(timers.isEmpty ? "No timers yet" : "Nothing scheduled this week")
                            .font(.headline)
                        Text("Schedule climate, charging or data refreshes. Start from a template below or tap +.")
                            .font(.footnote)
                            .foregroundStyle(ModernTheme.secondary)
                    }
                }
            }
        }
    }

    private func countdown(to date: Date) -> String {
        let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
        if minutes < 1 { return NSLocalizedString("now", comment: "Time until the timer runs") }
        if minutes < 60 * 24 { return String(format: NSLocalizedString("in %@", comment: "Time until the timer runs"), formatMinutes(minutes)) }
        let days = minutes / (60 * 24)
        return String(format: NSLocalizedString("in %d d", comment: "days"), days)
    }

    // MARK: Week at a glance

    private struct WeekPoint: Identifiable {
        let id: String
        let day: Date
        let hour: Double
        let command: String
    }

    private var commandNames: [String] { (1...5).map { TimerCommandStyle.name($0) } }

    private var weekPoints: [WeekPoint] {
        let cal = Calendar.current
        return upcoming.map { item in
            let c = cal.dateComponents([.hour, .minute], from: item.at)
            return WeekPoint(id: "\(item.timer.id ?? 0)-\(item.at.timeIntervalSince1970)",
                             day: cal.startOfDay(for: item.at),
                             hour: 24 - (Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60),
                             command: TimerCommandStyle.name(item.timer.commandType))
        }
    }

    private var weekSection: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 7, to: today) ?? today
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Next 7 days")
            ModernCard {
                Chart(weekPoints) { p in
                    PointMark(
                        x: .value("Day", p.day, unit: .day),
                        y: .value("Time", p.hour)
                    )
                    .symbolSize(90)
                    .foregroundStyle(by: .value("Command", p.command))
                }
                .chartForegroundStyleScale(domain: commandNames,
                                           range: (1...5).map { TimerCommandStyle.of($0).color })
                .chartLegend(position: .bottom, alignment: .leading)
                .chartXScale(domain: today...end)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisGridLine().foregroundStyle(ModernTheme.hairline)
                        AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    }
                }
                .chartYScale(domain: 0...24)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0.0, 6.0, 12.0, 18.0, 24.0]) { v in
                        AxisGridLine().foregroundStyle(ModernTheme.hairline)
                        AxisValueLabel {
                            if let h = v.as(Double.self) { Text(String(format: "%02d:00", Int(24 - h))) }
                        }
                    }
                }
                .frame(height: 220)
            }
        }
    }

    // MARK: Agenda

    private var agendaSection: some View {
        let cal = Calendar.current
        let items = Array(upcoming.prefix(12))
        return VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Upcoming")
            VStack(spacing: 0) {
                if items.isEmpty {
                    Text("No enabled timers in the next 7 days.")
                        .font(.footnote)
                        .foregroundStyle(ModernTheme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    if index > 0 { Divider().overlay(ModernTheme.hairline).padding(.leading, 52) }
                    let style = TimerCommandStyle.of(item.timer.commandType)
                    HStack(spacing: 14) {
                        Image(systemName: style.icon)
                            .font(.system(size: 17, weight: .light))
                            .foregroundStyle(style.color)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.timer.name).font(.system(size: 15, weight: .medium))
                            Text(dayLabel(item.at, cal: cal))
                                .font(.caption)
                                .foregroundStyle(ModernTheme.secondary)
                        }
                        Spacer()
                        Text(item.at.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                }
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
        }
    }

    private func dayLabel(_ d: Date, cal: Calendar) -> String {
        if cal.isDateInToday(d) { return NSLocalizedString("Today", comment: "Day in the timer agenda") }
        if cal.isDateInTomorrow(d) { return NSLocalizedString("Tomorrow", comment: "Day in the timer agenda") }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    // MARK: Timer list

    private func timerList(_ title: LocalizedStringKey, _ list: [CommandTimerSetting]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: title)
            VStack(spacing: 12) {
                ForEach(list, id: \.id) { t in
                    timerCard(t)
                }
            }
        }
    }

    private func timerCard(_ t: CommandTimerSetting) -> some View {
        let style = TimerCommandStyle.of(t.commandType)
        let enabled = t.isEnabled == true
        return ModernCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    NavigationLink {
                        TimerEditView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car, timer: t)
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: style.icon)
                                .font(.system(size: 18, weight: .light))
                                .foregroundStyle(enabled ? style.color : ModernTheme.tertiary)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill((enabled ? style.color : ModernTheme.tertiary).opacity(0.15)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(DateUtils.parseAndFormatToLocalTimerTime(t.time) ?? "--")
                                    .font(.system(size: 28, weight: .light, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(enabled ? .white : ModernTheme.secondary)
                                Text(t.name).font(.subheadline.weight(.medium))
                                Text(style.title).font(.caption).foregroundStyle(ModernTheme.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if let id = t.id, busyIDs.contains(id) {
                        ProgressView().tint(.white)
                    } else {
                        Toggle("", isOn: Binding(get: { t.isEnabled == true },
                                                 set: { value in Task { await setEnabled(t, value) } }))
                            .labelsHidden()
                            .tint(ModernTheme.active)
                    }
                }

                if t.timerType == 1 {
                    WeekdayChips(active: TimerSchedule.localWeekdays(t), dimmed: !enabled)
                } else if let date = DateUtils.correctDateBasedOnTimerTime(t) {
                    Label(date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()), systemImage: "calendar")
                        .font(.caption)
                        .foregroundStyle(ModernTheme.secondary)
                }

                HStack {
                    if let next = TimerSchedule.nextRun(t, after: now) {
                        Text("Next: \(next.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                    } else if t.timerType != 1 && enabled {
                        Text("Already ran or date passed")
                    }
                    Spacer()
                    if t.lastCommandExecution != nil {
                        Text(lastRunText(t))
                    }
                }
                .font(.caption2)
                .foregroundStyle(ModernTheme.tertiary)
            }
        }
        .contextMenu {
            if let sendCommand, let command = t.commandType {
                Button {
                    Haptics.thunk()
                    Task { await sendCommand(command, true, nil) }
                } label: {
                    Label("Run now", systemImage: "play.fill")
                }
            }
            Button(role: .destructive) {
                pendingDelete = t
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func lastRunText(_ t: CommandTimerSetting) -> String {
        let when = relativeTime(t.lastCommandExecution) ?? "--"
        let result = t.lastCommandResult != -1 ? (t.lastCommandResultDisplay ?? "--") : "--"
        return String(format: NSLocalizedString("Last run %@ · %@", comment: "When the timer last ran and its result"), when, result)
    }

    // MARK: Templates

    private struct Template: Identifiable {
        let id: String
        let name: String
        let command: Int
        let hour: Int
        let minute: Int
        let weekdays: Bool
        let icon: String
        let subtitle: LocalizedStringKey
    }

    private var templates: [Template] {
        var list: [Template] = [
            Template(id: "preheat", name: NSLocalizedString("Weekday pre-heat", comment: "Timer template name"), command: 3, hour: 7, minute: 0,
                     weekdays: true, icon: "fan", subtitle: "A/C on · Mon–Fri 07:00"),
            Template(id: "night", name: NSLocalizedString("Night charge", comment: "Timer template name"), command: 2, hour: 1, minute: 0,
                     weekdays: false, icon: "bolt.fill", subtitle: "Charge start · every day 01:00"),
            Template(id: "refresh", name: NSLocalizedString("Morning refresh", comment: "Timer template name"), command: 1, hour: 6, minute: 30,
                     weekdays: false, icon: "arrow.clockwise", subtitle: "Refresh data · every day 06:30"),
        ]
        if car?.supports(3) == false { list.removeAll { $0.command == 3 } }
        if car?.supports(2) == false { list.removeAll { $0.command == 2 } }
        return list
    }

    private func preset(_ tpl: Template) -> CommandTimerSetting {
        let local = Calendar.current.date(bySettingHour: tpl.hour, minute: tpl.minute, second: 0, of: Date()) ?? Date()
        var t = CommandTimerSetting(name: tpl.name, time: DateUtils.formatToUTCTimerTime(local) ?? "00:00")
        t.timerType = 1
        t.commandType = tpl.command
        t.isEnabled = true
        let cal = Calendar.current
        let localDays: Set<Int> = tpl.weekdays ? [2, 3, 4, 5, 6] : [1, 2, 3, 4, 5, 6, 7]
        var utcDays = Set<Int>()
        for i in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: i, to: local),
                  localDays.contains(cal.component(.weekday, from: day)) else { continue }
            utcDays.insert(TimerSchedule.utc.component(.weekday, from: day))
        }
        t.isWeekdaySun = utcDays.contains(1)
        t.isWeekdayMon = utcDays.contains(2)
        t.isWeekdayTue = utcDays.contains(3)
        t.isWeekdayWed = utcDays.contains(4)
        t.isWeekdayThu = utcDays.contains(5)
        t.isWeekdayFri = utcDays.contains(6)
        t.isWeekdaySat = utcDays.contains(7)
        return t
    }

    private var templatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModernSectionTitle(text: "Templates")
            VStack(spacing: 0) {
                ForEach(Array(templates.enumerated()), id: \.element.id) { index, tpl in
                    if index > 0 { Divider().overlay(ModernTheme.hairline).padding(.leading, 52) }
                    NavigationLink {
                        TimerEditView(token: $token, refreshToken: $refreshToken, serverUrl: $serverUrl, car: $car,
                                      timer: nil, preset: preset(tpl))
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: tpl.icon)
                                .font(.system(size: 17, weight: .light))
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tpl.name).font(.system(size: 15, weight: .medium))
                                Text(tpl.subtitle).font(.caption).foregroundStyle(ModernTheme.secondary)
                            }
                            Spacer()
                            Image(systemName: "plus.circle")
                                .foregroundStyle(ModernTheme.active)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ModernTheme.surface))
        }
    }

    // MARK: Network

    private func load() async {
        guard let vin = car?.vin else { return }
        if !loaded { timers = car?.timerCommands ?? [] }
        do {
            let list = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).timers.get).value
            }
            timers = list
            car?.timerCommands = list
        } catch {
            print("Timers unavailable: \(error)")
            if timers.isEmpty { timers = car?.timerCommands ?? [] }
        }
        loaded = true
    }

    private func setEnabled(_ t: CommandTimerSetting, _ enabled: Bool) async {
        guard let vin = car?.vin, let id = t.id else { return }
        Haptics.tap()
        busyIDs.insert(id)
        var body = CommandTimerSetting(name: t.name, time: t.time)
        body.id = id
        body.timerType = t.timerType
        body.commandType = t.commandType
        body.date = t.date
        body.isWeekdayMon = t.isWeekdayMon
        body.isWeekdayTue = t.isWeekdayTue
        body.isWeekdayWed = t.isWeekdayWed
        body.isWeekdayThu = t.isWeekdayThu
        body.isWeekdayFri = t.isWeekdayFri
        body.isWeekdaySat = t.isWeekdaySat
        body.isWeekdaySun = t.isWeekdaySun
        body.isEnabled = enabled
        let request = body
        do {
            let updated = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).timers.id(String(id)).patch(request)).value
            }
            if let i = timers.firstIndex(where: { $0.id == id }) { timers[i] = updated }
            car?.timerCommands = timers
        } catch {
            errorMsg = errorText(error)
        }
        busyIDs.remove(id)
    }

    private func delete(_ t: CommandTimerSetting) async {
        guard let vin = car?.vin, let id = t.id else { return }
        busyIDs.insert(id)
        do {
            _ = try await session.authorized { client in
                try await client.send(Paths.api.car.vin(vin).timers.id(String(id)).delete)
            }
            timers.removeAll { $0.id == id }
            car?.timerCommands = timers
        } catch {
            errorMsg = errorText(error)
        }
        busyIDs.remove(id)
    }
    
    private func errorText(_ error: Error) -> String {
        var msg = "Cannot connect to server. Please try again later."
        if let apiErr = error as? OCWAPIError {
            if apiErr.statusCode == 503 {
                msg = "Server is unavailable. Please try again later."
            } else {
                msg = apiErr.apiError?.detail ?? apiErr.apiError?.error ?? msg
            }
        }
        return msg
    }
}

private struct WeekdayChips: View {
    let active: Set<Int>
    var dimmed = false

    var body: some View {
        let cal = Calendar.current
        let symbols = cal.veryShortWeekdaySymbols
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let weekday = (cal.firstWeekday - 1 + i) % 7 + 1
                let on = active.contains(weekday)
                Text(symbols[weekday - 1])
                    .font(.caption.weight(.semibold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(on ? ModernTheme.active.opacity(dimmed ? 0.25 : 0.9) : ModernTheme.surfaceRaised))
                    .foregroundStyle(on ? .white : ModernTheme.tertiary)
            }
        }
    }
}
