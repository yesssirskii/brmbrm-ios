import Foundation

/// Mirrors the backend's DTOs. Property names match the JSON keys, so no CodingKeys are needed.
nonisolated enum UserRole: String, Codable, Hashable {
    case joyRider, joyDriver, admin

    var title: String {
        switch self {
        case .joyRider: "rider"
        case .joyDriver: "driver"
        case .admin: t("roles.admin")
        }
    }
}

nonisolated struct User: Codable, Hashable, Identifiable {
    let id: UUID
    let email: String
    /// Always lower-case, shown as "@ivan.kovac".
    let username: String
    let firstName: String
    let lastName: String
    let phoneNumber: String?
    let avatarUrl: String?
    let role: UserRole
    let createdAt: Date

    var fullName: String { "\(firstName) \(lastName)" }
}

/// The backend's username rules, so the app can say what's wrong before sending.
nonisolated enum Username {
    static var rules: String { t("auth.username_rules") }

    /// "@Ivan.Kovac " -> "ivan.kovac", the form the backend stores.
    static func normalize(_ text: String) -> String {
        var username = text.trimmingCharacters(in: .whitespaces).lowercased()
        if username.hasPrefix("@") { username.removeFirst() }
        return username
    }

    static func isValid(_ username: String) -> Bool {
        username.wholeMatch(of: /[a-z0-9._]{3,20}/) != nil
    }
}

/// Body of `PUT /api/me`. The endpoint replaces every field, so send the current values for the ones you don't change.
nonisolated struct UpdateMeRequest: Encodable {
    let username: String
    let firstName: String
    let lastName: String
    let phoneNumber: String?

    /// Copies the user, changing only what's passed.
    init(_ user: User, username: String? = nil, phoneNumber: String?? = nil) {
        self.username = username ?? user.username
        firstName = user.firstName
        lastName = user.lastName
        // `.some(nil)` removes the number; leaving it out keeps it.
        self.phoneNumber = phoneNumber ?? user.phoneNumber
    }
}

nonisolated struct RiderProfile: Codable, Hashable {
    let dateOfBirth: String?
    let ratingAverage: Double
    let ratingCount: Int
    let completedRides: Int
}

nonisolated struct DriverProfile: Codable, Hashable {
    let bio: String?
    let city: String?
    let baseLatitude: Double?
    let baseLongitude: Double?
    let baseAddress: String?
    let serviceRadiusKm: Int
    let timeZoneId: String
    let isAcceptingRides: Bool
    let isVerified: Bool
    let ratingAverage: Double
    let ratingCount: Int
    let completedRides: Int
}

/// `GET /api/me`: the logged-in user plus the profile for their role.
nonisolated struct Me: Codable, Hashable {
    let user: User
    let riderProfile: RiderProfile?
    let driverProfile: DriverProfile?
}

/// Phone numbers are optional and only shared with the other person while a ride is confirmed or under way.
nonisolated enum PhoneNumber {
    /// Trimmed, or nil when nothing was typed.
    static func normalize(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Loose on purpose (numbers are written in many ways): 6 to 15 digits, a "+" only at the start.
    static func isValid(_ text: String) -> Bool {
        let digits = text.filter { ("0"..."9").contains($0) }
        guard (6...15).contains(digits.count), text.count <= 32, text.lastIndex(of: "+").map({ $0 == text.startIndex }) ?? true else { return false }
        return text.allSatisfy { ("0"..."9").contains($0) || "+ ()-/.".contains($0) }
    }
}
