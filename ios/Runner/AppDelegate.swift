import AVFoundation
import ActivityKit
import Flutter
import SwiftData
import UIKit
import UserNotifications
import WidgetKit

@Model final class SavedLobby {
  var payload: String
  init(_ payload: String) { self.payload = payload }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var database: ModelContainer?
  private var channel: FlutterMethodChannel?
  private let speech = AVSpeechSynthesizer()
  private var activityTask: Task<Void, Never>?
  private var snapshot: [String: Any] = [:]

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    channel = FlutterMethodChannel(
      name: "afk/lobby", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel?.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    NotificationCenter.default.addObserver(
      self, selector: #selector(signal), name: LobbyGroup.action, object: nil)
    UNUserNotificationCenter.current().delegate = self
  }
  @objc private func signal() { channel?.invokeMethod("action", arguments: nil) }
  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    do {
      switch call.method {
      case "photoFolder": result(try photoFolder().path)
      case "pickPhoto": pickPhoto(result)
      case "takePhoto": takePhoto(result)
      case "solid": result(UIAccessibility.isReduceTransparencyEnabled)
      case "load", "save":
        if database == nil { database = try ModelContainer(for: SavedLobby.self) }
        let ctx = database!.mainContext
        let existing = try ctx.fetch(FetchDescriptor<SavedLobby>()).first
        if call.method == "load" {
          result(existing?.payload)
          return
        }
        guard let m = call.arguments as? [String: Any], let json = m["state"] as? String else {
          throw CocoaError(.coderInvalidValue)
        }
        if let existing { existing.payload = json } else { ctx.insert(SavedLobby(json)) }
        try ctx.save()
        let keys = ["water", "goal", "done", "total", "remaining", "day"]
        if keys.contains(where: { String(describing: m[$0]) != String(describing: snapshot[$0]) }) {
          for k in keys { LobbyGroup.store.set(m[k], forKey: k) }
          WidgetCenter.shared.reloadAllTimelines()
        }
        syncSystem(m)
        snapshot = m
        result(nil)
      case "consume":
        let list = LobbyGroup.store.stringArray(forKey: "pending") ?? []
        LobbyGroup.store.removeObject(forKey: "pending")
        result(list)
      case "notifications":
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
          [weak self] granted, _ in
          DispatchQueue.main.async {
            if granted, let self { self.schedule(self.snapshot) }
            result(granted)
          }
        }
      case "speak":
        let text = call.arguments as? String ?? ""
        if !speech.isSpeaking {
          let speechLine = AVSpeechUtterance(string: text)
          speechLine.voice = AVSpeechSynthesisVoice(language: "en-US")
          speech.speak(speechLine)
        }
        result(nil)
      case "invite":
        guard
          let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
          var host = scene.keyWindow?.rootViewController
        else {
          result(nil)
          return
        }
        while let presented = host.presentedViewController { host = presented }
        let share = UIActivityViewController(
          activityItems: [
            "One minute AFK? Join me for a stretch and a glass of water after this match."
          ], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = host.view
        share.popoverPresentationController?.sourceRect = CGRect(
          x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
        host.present(share, animated: true)
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "storage", message: error.localizedDescription, details: nil))
    }
  }
  var photoReply: FlutterResult?
  private func schedule(_ m: [String: Any]) {
    let center = UNUserNotificationCenter.current()
    let id = "afk.break"
    center.removePendingNotificationRequests(withIdentifiers: [id])
    guard m["remind"] as? Bool == true, let deadline = m["deadline"] as? Double else { return }
    let content = UNMutableNotificationContent()
    content.title = "Break time · " + (m["name"] as? String ?? "Nova")
    content.body =
      m["name"] as? String == "Kai"
      ? "Match over? Stand up and reset." : "Take one quiet minute. I’ll keep your place."
    content.sound = .default
    center.add(
      UNNotificationRequest(
        identifier: id, content: content,
        trigger: UNTimeIntervalNotificationTrigger(
          timeInterval: max(1, deadline - Date.now.timeIntervalSince1970), repeats: false)))
  }
  private func syncSystem(_ m: [String: Any]) {
    schedule(m)
    let previous = activityTask
    activityTask = Task { @MainActor in
      await previous?.value
      let active = Activity<LobbyActivity>.activities
      guard m["live"] as? Bool == true, m["running"] as? Bool == true,
        ActivityAuthorizationInfo().areActivitiesEnabled, let end = m["deadline"] as? Double,
        let start = m["started"] as? Double
      else {
        for a in active { await a.end(nil, dismissalPolicy: .immediate) }
        return
      }
      let s = LobbyActivity.ContentState(
        name: m["name"] as? String ?? "Nova", mode: m["mode"] as? String ?? "Ranked",
        start: Date(timeIntervalSince1970: start), deadline: Date(timeIntervalSince1970: end),
        message: m["message"] as? String ?? "")
      let content = ActivityContent(state: s, staleDate: s.deadline)
      if let a = active.first {
        if a.content.state != s { await a.update(content) }
      } else {
        _ = try? Activity.request(
          attributes: LobbyActivity(title: "IB and S Afk Mode"), content: content, pushType: nil)
      }
    }
  }
}
