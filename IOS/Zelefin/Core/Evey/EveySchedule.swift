import Foundation

/// A kids profile's opening hours. Outside them Evey locks the profile on every device.
struct EveySchedule: Codable, Equatable, Sendable {
    struct Range: Codable, Equatable, Sendable {
        /// Minutes after midnight, in the server's time zone.
        var start: Int
        var end: Int
    }

    struct Rule: Codable, Equatable, Sendable {
        /// 0 is Sunday.
        var days: [Int]
        var ranges: [Range]
    }

    var enabled: Bool
    /// "week" groups weekdays and the weekend; "daily" has a rule for each day.
    var mode: String
    var rules: [Rule]
}

struct EveyScheduleState: Decodable, Sendable {
    struct Access: Decodable, Sendable {
        var open: Bool?
    }

    var isKids: Bool?
    var schedule: EveySchedule?
    /// What Evey suggests for a profile that has none yet.
    var proposal: EveySchedule?
    var access: Access?
    var timezone: String?
}

extension EveyLibraryClient {
    private struct Account: Decodable { var id: String }

    func kidsProfiles() async throws -> [EveyProfile] {
        let account = try await api.decode(Account.self, "/api/v1/users/me")
        let list = try await api.decode(EveyProfileList.self, "/api/v1/users/\(account.id)/profiles")
        return (list.profiles ?? []).filter { $0.isKids == true }
    }

    func scheduleState(profileID: String) async throws -> EveyScheduleState {
        try await api.decode(EveyScheduleState.self, "/api/v1/profiles/\(profileID)/schedule")
    }

    func saveSchedule(_ schedule: EveySchedule, profileID: String) async throws {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(schedule))
        _ = try await api.data("PUT", "/api/v1/profiles/\(profileID)/schedule", body: api.json(["schedule": object]))
    }

    /// Opens a locked profile with the parental PIN.
    func unlockSchedule(profileID: String, pin: String) async throws {
        _ = try await api.data("POST", "/api/v1/profiles/\(profileID)/schedule/unlock", body: api.json(["pin": pin]))
    }
}
