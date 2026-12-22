import Flutter
import ImageIO
import Network
import UIKit

/// The small native part of Adasa: encodes masked frames off the main thread,
/// gives the SDK a folder that is never backed up, asks iOS for time to
/// finish uploads after the app goes to the background, and says what network
/// and time zone the phone is on.
///
/// Masking happens in Dart before the pixels get here.
public class AdasaPlugin: NSObject, FlutterPlugin {
  private let encoder = DispatchQueue(label: "io.adasa.encode", qos: .utility)
  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
  /// Needs no permission, and asks the user nothing.
  private let pathMonitor = NWPathMonitor()
  private var network: String?

  override init() {
    super.init()
    pathMonitor.pathUpdateHandler = { [weak self] path in
      let kind = AdasaPlugin.describe(path)
      DispatchQueue.main.async { self?.network = kind }
    }
    pathMonitor.start(queue: DispatchQueue(label: "io.adasa.network", qos: .utility))
  }

  deinit {
    pathMonitor.cancel()
  }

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
    case "context":
      result(context())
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

  /// The network, the time zone, and whether the app came from TestFlight or
  /// the App Store. iOS no longer tells apps the carrier, or where the phone
  /// is without asking for its location, so neither is here.
  private func context() -> [String: String] {
    var reply = ["timeZone": TimeZone.current.identifier]
    if let network = network { reply["network"] = network }
    if let store = AdasaPlugin.store() { reply["store"] = store }
    return reply
  }

  static func describe(_ path: NWPath) -> String {
    guard path.status == .satisfied else { return "none" }
    if path.usesInterfaceType(.wifi) { return "wifi" }
    if path.usesInterfaceType(.cellular) { return "cellular" }
    if path.usesInterfaceType(.wiredEthernet) { return "ethernet" }
    return "other"
  }

  /// TestFlight builds hold a sandbox receipt, App Store ones a receipt.
  /// Builds from Xcode, and the simulator, hold none.
  static func store() -> String? {
    #if targetEnvironment(simulator)
      return nil
    #else
      guard let receipt = Bundle.main.appStoreReceiptURL,
        FileManager.default.fileExists(atPath: receipt.path)
      else { return nil }
      return receipt.lastPathComponent == "sandboxReceipt" ? "testflight" : "app_store"
    #endif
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
