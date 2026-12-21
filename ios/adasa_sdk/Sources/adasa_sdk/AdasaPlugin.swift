import Flutter
import ImageIO
import UIKit

/// The small native part of Adasa: encodes masked frames off the main thread,
/// gives the SDK a folder that is never backed up, and asks iOS for time to
/// finish uploads after the app goes to the background.
///
/// Masking happens in Dart before the pixels get here.
public class AdasaPlugin: NSObject, FlutterPlugin {
  private let encoder = DispatchQueue(label: "io.adasa.encode", qos: .utility)
  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "io.adasa/sdk", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(AdasaPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "encode":
      encode(call.arguments as? [String: Any] ?? [:], result: result)
    case "storageDirectory":
      result(storageDirectory())
    case "beginBackgroundWork":
      beginBackgroundWork()
      result(nil)
    case "endBackgroundWork":
      endBackgroundWork()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func encode(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let rgba = (args["rgba"] as? FlutterStandardTypedData)?.data,
      let width = args["width"] as? Int,
      let height = args["height"] as? Int,
      width > 0, height > 0, rgba.count >= width * height * 4
    else {
      result(
        FlutterError(
          code: "bad_frame", message: "The frame's size does not match its pixels",
          details: nil))
      return
    }
    let quality = args["quality"] as? Int ?? 30
    let previous = args["previousHash"] as? String
    encoder.async {
      let hash = AdasaPlugin.fnv1a64(rgba)
      var reply: [String: Any] = ["hash": hash, "codec": "jpeg"]
      if hash != previous {
        // ImageIO cannot write WebP, so iOS frames are JPEG.
        guard let jpeg = AdasaPlugin.jpeg(rgba, width: width, height: height, quality: quality)
        else {
          DispatchQueue.main.async {
            result(
              FlutterError(code: "encode_failed", message: "JPEG encoding failed", details: nil))
          }
          return
        }
        reply["data"] = FlutterStandardTypedData(bytes: jpeg)
      }
      DispatchQueue.main.async { result(reply) }
    }
  }

  /// [rgba] has 4 bytes per pixel, R, G, B, A, premultiplied, as Flutter's
  /// rawRgba gives them.
  static func jpeg(_ rgba: Data, width: Int, height: Int, quality: Int) -> Data? {
    guard let provider = CGDataProvider(data: rgba as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return nil }
    let out = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil)
    else { return nil }
    let options = [kCGImageDestinationLossyCompressionQuality: Double(quality) / 100.0]
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return out as Data
  }

  /// 64-bit FNV-1a as 16 hex characters. The same as on Android.
  static func fnv1a64(_ data: Data) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
      for byte in bytes {
        hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
      }
    }
    return String(format: "%016llx", hash)
  }

  private func storageDirectory() -> String? {
    guard
      var url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("adasa", isDirectory: true)
    else { return nil }
    do {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
      return url.path
    } catch {
      return nil
    }
  }

  /// About 30 seconds to finish sending after the app is left.
  private func beginBackgroundWork() {
    guard backgroundTask == .invalid else { return }
    backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "adasa.upload") {
      [weak self] in self?.endBackgroundWork()
    }
  }

  private func endBackgroundWork() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }
}
