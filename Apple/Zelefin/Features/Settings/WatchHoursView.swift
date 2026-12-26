import SwiftUI

/// Evey's opening hours for kids profiles.
struct WatchHoursView: View {
    @Environment(SessionStore.self) private var session
    @State private var profiles: [EveyProfile] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let errorMessage {
                Section {
                    SettingsStatusText(text: errorMessage, isError: true)
                }
                .zelefinRowBackground()
            }
            Section {
                if isLoading {
                    SkeletonList()
                        .frame(maxWidth: .infinity)
                } else if profiles.isEmpty, errorMessage == nil {
                    SettingsStackedRow(title: "No kids profiles", subtitle: "Add one in Evey to set when it can watch.")
                } else {
                    ForEach(profiles) { profile in
                        NavigationLink(profile.name) {
                            ProfileWatchHoursView(profile: profile)
                        }
                    }
                }
            } header: {
                Text("Kids Profiles")
            }
            .zelefinRowBackground()
        }
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: "Watch Hours", systemImage: "clock")
        .task { await load() }
    }

    private func load() async {
        defer { isLoading = false }
        guard let library = session.library as? EveyLibraryClient else { return }
        do {
            profiles = try await library.kidsProfiles()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ProfileWatchHoursView: View {
    let profile: EveyProfile

    @Environment(SessionStore.self) private var session
    @State private var schedule: EveySchedule?
    @State private var timezone = ""
    @State private var isOpen = true
    @State private var pin = ""
    @State private var status: String?
    @State private var failed = false
    @State private var isSaving = false

    private var library: EveyLibraryClient? { session.library as? EveyLibraryClient }

    var body: some View {
        List {
            if let status {
                Section {
                    SettingsStatusText(text: status, isError: failed)
                }
                .zelefinRowBackground()
            }
            if !isOpen {
                Section {
                    ZelefinSettingsTextField("Parental PIN", text: $pin, secure: true)
                    Button("Unlock Now") {
                        Task { await unlock() }
                    }
                    .disabled(pin.count < 4)
                } header: {
                    Text("Locked Right Now")
                }
                .zelefinRowBackground()
            }
            if let schedule {
                Section {
                    Toggle("Limit to Watch Hours", isOn: Binding(
                        get: { schedule.enabled },
                        set: { self.schedule?.enabled = $0 }
                    ))
                } footer: {
                    Text("Outside these hours the profile locks on every device, playback included. Times follow the server's time zone\(timezone.isEmpty ? "" : " (\(timezone))").")
                }
                .zelefinRowBackground()
                if schedule.enabled {
                    ForEach(schedule.rules.indices, id: \.self) { index in
                        ruleSection(index)
                    }
                }
                Section {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                }
                .zelefinRowBackground()
            } else if status == nil {
                SkeletonList()
                    .frame(maxWidth: .infinity)
                    .zelefinRowBackground()
            }
        }
        .zelefinInsetGroupedList()
        .zelefinSettingsChrome(title: profile.name, systemImage: "clock")
        .task { await load() }
    }

    private func ruleSection(_ index: Int) -> some View {
        let rule = schedule?.rules[index]
        return Section {
            ForEach((rule?.ranges ?? []).indices, id: \.self) { range in
                timePicker("From", rule: index, range: range, at: \.start, choices: 0 ... 1410)
                timePicker("To", rule: index, range: range, at: \.end, choices: 30 ... 1440)
                Button("Remove These Hours", role: .destructive) {
                    schedule?.rules[index].ranges.remove(at: range)
                }
            }
            Button("Add Hours") {
                schedule?.rules[index].ranges.append(EveySchedule.Range(start: 16 * 60, end: 20 * 60))
            }
        } header: {
            Text(dayNames(rule?.days ?? []))
        }
        .zelefinRowBackground()
    }

    private func timePicker(
        _ title: String,
        rule: Int,
        range: Int,
        at field: WritableKeyPath<EveySchedule.Range, Int>,
        choices: ClosedRange<Int>
    ) -> some View {
        // A row just removed can still be asked for its value once more.
        func exists() -> Bool {
            guard let rules = schedule?.rules, rules.indices.contains(rule) else { return false }
            return rules[rule].ranges.indices.contains(range)
        }
        let selection = Binding<Int>(
            get: { exists() ? schedule?.rules[rule].ranges[range][keyPath: field] ?? 0 : 0 },
            set: { if exists() { schedule?.rules[rule].ranges[range][keyPath: field] = $0 } }
        )
        // Half-hour steps, plus whatever Evey already holds.
        let times = Set(stride(from: choices.lowerBound, through: choices.upperBound, by: 30))
            .union([selection.wrappedValue])
            .sorted()
        return Picker(title, selection: selection) {
            ForEach(times, id: \.self) { minutes in
                Text(clock(minutes)).tag(minutes)
            }
        }
    }

    private func clock(_ minutes: Int) -> String {
        if minutes >= 1440 { return "Midnight" }
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func dayNames(_ days: [Int]) -> String {
        if Set(days) == [1, 2, 3, 4, 5] { return "Monday to Friday" }
        if Set(days) == [6, 0] { return "Saturday and Sunday" }
        let names = Calendar.current.weekdaySymbols
        return days.compactMap { names.indices.contains($0) ? names[$0] : nil }.joined(separator: ", ")
    }

    private func load() async {
        guard let library else { return }
        do {
            let state = try await library.scheduleState(profileID: profile.id)
            var loaded = state.schedule ?? state.proposal
            // A suggestion isn't in force until it is saved.
            if state.schedule == nil { loaded?.enabled = false }
            schedule = loaded ?? EveySchedule(enabled: false, mode: "week", rules: [])
            timezone = state.timezone ?? ""
            isOpen = state.access?.open ?? true
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }

    private func save() async {
        guard let library, let schedule else { return }
        if schedule.enabled, schedule.rules.flatMap(\.ranges).contains(where: { $0.start == $0.end }) {
            status = "A time range can't start and end at the same time."
            failed = true
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await library.saveSchedule(schedule, profileID: profile.id)
            status = "Watch hours saved."
            failed = false
            await load()
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }

    private func unlock() async {
        guard let library else { return }
        do {
            try await library.unlockSchedule(profileID: profile.id, pin: pin)
            pin = ""
            status = "Unlocked."
            failed = false
            await load()
        } catch {
            status = error.localizedDescription
            failed = true
        }
    }
}
