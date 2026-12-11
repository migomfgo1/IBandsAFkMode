import ActivityKit
import AppIntents
import Foundation

struct LobbyActivity: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var name: String
    var mode: String
    var start: Date
    var deadline: Date
    var message: String
  }
  let title: String
}

enum LobbyGroup {
  static let store = UserDefaults(suiteName: "group.ibsafkmode.ibsafkmode.ibsafkmode")!
  static let action = Notification.Name("LobbyPendingAction")
  @MainActor static func enqueue(_ value: String) {
    var pending = store.stringArray(forKey: "pending") ?? []
    pending.append(value)
    store.set(pending, forKey: "pending")
    NotificationCenter.default.post(name: action, object: nil)
  }
}

struct TakeBreak: LiveActivityIntent {
  static var title: LocalizedStringResource = "Take a break"
  static var openAppWhenRun = true
  @MainActor func perform() async throws -> some IntentResult {
    LobbyGroup.enqueue("break")
    return .result()
  }
}
struct DrinkWater: LiveActivityIntent {
  static var title: LocalizedStringResource = "Log a glass of water"
  static var openAppWhenRun = true
  @MainActor func perform() async throws -> some IntentResult {
    LobbyGroup.enqueue("water")
    return .result()
  }
}
