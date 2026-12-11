import AVFoundation
import Flutter
import SwiftData
import UIKit
import UserNotifications

@Model final class SavedLobby {
  var payload: String
  init(_ payload: String) { self.payload = payload }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var database: ModelContainer?
  private var channel: FlutterMethodChannel?
  private let speech = AVSpeechSynthesizer()
  private var snapshot: [String: Any] = [:]

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    channel = FlutterMethodChannel(
      name: "afk/lobby", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel?.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    UNUserNotificationCenter.current().delegate = self
  }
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
        schedule(m)
        snapshot = m
        result(nil)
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
}
