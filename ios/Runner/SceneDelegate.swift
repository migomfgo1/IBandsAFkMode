import AVFoundation
import PhotosUI
import ImageIO
import UniformTypeIdentifiers
import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {

}

extension AppDelegate: PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
  func photoFolder() throws -> URL {
    let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true)
    let folder = root.appendingPathComponent("Attachments", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  private func presenter() -> UIViewController? {
    guard var host = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })?
      .keyWindow?.rootViewController else { return nil }
    while let presented = host.presentedViewController { host = presented }
    return host
  }

  func takePhoto(_ reply: @escaping FlutterResult) {
    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      reply(FlutterError(code: "camera", message: "Camera unavailable. Choose a photo from your library.", details: nil))
      return
    }
    guard photoReply == nil else {
      reply(FlutterError(code: "busy", message: "A photo picker is already open.", details: nil))
      return
    }
    photoReply = reply
    AVCaptureDevice.requestAccess(for: .video) { granted in
      DispatchQueue.main.async {
        guard granted else {
          self.finishPhoto(FlutterError(code: "permission", message: "Allow camera access in Settings to take a photo.", details: nil))
          return
        }
        guard let host = self.presenter() else {
          self.finishPhoto(FlutterError(code: "camera", message: "Camera unavailable. Please try again.", details: nil))
          return
        }
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.mediaTypes = [UTType.image.identifier]
        camera.delegate = self
        camera.modalPresentationStyle = .fullScreen
        host.present(camera, animated: true)
      }
    }
  }

  private func finishPhoto(_ result: Any?) {
    let reply = photoReply
    photoReply = nil
    reply?(result)
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true) { self.finishPhoto(nil) }
  }

  private func saveAttachment(_ image: UIImage) throws -> String {
    guard let bytes = image.jpegData(compressionQuality: 0.82) else {
      throw CocoaError(.fileWriteUnknown)
    }
    let name = UUID().uuidString + ".jpg"
    try bytes.write(to: photoFolder().appendingPathComponent(name), options: .atomic)
    return name
  }

  func imagePickerController(_ picker: UIImagePickerController,
                             didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
    let image = info[.originalImage] as? UIImage
    picker.dismiss(animated: true) {
      do {
        guard let image, let thumb = image.preparingThumbnail(of: CGSize(width: 1600, height: 1600))
        else { throw CocoaError(.fileReadCorruptFile) }
        self.finishPhoto(try self.saveAttachment(thumb))
      } catch {
        self.finishPhoto(FlutterError(code: "photo", message: "Could not save this photo.", details: nil))
      }
    }
  }

  func pickPhoto(_ reply: @escaping FlutterResult) {
    guard photoReply == nil, let host = presenter() else {
      reply(FlutterError(code: "picker", message: "Photo picker is unavailable.", details: nil))
      return
    }
    var config = PHPickerConfiguration()
    config.filter = .images
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    photoReply = reply
    host.present(picker, animated: true)
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    let reply = photoReply
    photoReply = nil
    picker.dismiss(animated: true)
    guard let provider = results.first?.itemProvider else { reply?(nil); return }
    provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
      do {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                       kCGImageSourceCreateThumbnailWithTransform: true,
                                       kCGImageSourceThumbnailMaxPixelSize: 1600]
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw CocoaError(.fileReadCorruptFile) }
        let name = try self.saveAttachment(UIImage(cgImage: image))
        DispatchQueue.main.async { reply?(name) }
      } catch {
        DispatchQueue.main.async {
          reply?(FlutterError(code: "photo", message: "Could not save this photo.", details: nil))
        }
      }
    }
  }

}
