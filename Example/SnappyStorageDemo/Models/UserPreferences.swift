import Foundation

struct UserPreferences: Codable {

    var displayName: String = ""
    var notificationsEnabled: Bool = true
    var accentColorName: String = "blue"
}
