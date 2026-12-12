// macOS stand-ins for the iOS-only APIs the project uses, so check.sh can type-check the app and widget and run the
// unit tests on a Mac without the iOS SDK. Nothing here runs on a device; images and drawing do nothing.
// When the project starts using another iOS-only API, check.sh reports it as missing: add a stand-in here.
import Foundation
import AppKit
import SwiftUI

// ZIPFoundation (a package only the Xcode project resolves)
extension FileManager { func unzipItem(at: URL, to: URL) throws {} }

// UIKit
typealias UIColor = NSColor
final class UIPasteboard { static let general = UIPasteboard(); var string: String? }
final class UIDevice {
    static let current = UIDevice()
    enum BatteryState { case unknown, unplugged, charging, full }
    var isBatteryMonitoringEnabled = false
    var batteryLevel: Float = -1
    var batteryState: BatteryState = .unknown
}
final class UIImage {
    enum Orientation { case up, down, left, right, upMirrored, downMirrored, leftMirrored, rightMirrored }
    var cgImage: CGImage?
    var size: CGSize = .zero
    var scale: CGFloat = 1
    var imageOrientation: Orientation = .up
    init?(contentsOfFile path: String) { return nil }
    init?(data: Data) { return nil }
    init?(named name: String) { return nil }
    init?(named name: String, in bundle: Bundle?, with configuration: Any?) { return nil }
    init(cgImage: CGImage) { self.cgImage = cgImage }
    init(cgImage: CGImage, scale: CGFloat, orientation: Orientation) { self.cgImage = cgImage; self.scale = scale; imageOrientation = orientation }
    func pngData() -> Data? { nil }
    func jpegData(compressionQuality: CGFloat) -> Data? { nil }
    func draw(in rect: CGRect) {}
    func draw(at point: CGPoint) {}
    func draw(at point: CGPoint, blendMode: CGBlendMode, alpha: CGFloat) {}
    func draw(in rect: CGRect, blendMode: CGBlendMode, alpha: CGFloat) {}
    func preparingThumbnail(of size: CGSize) -> UIImage? { nil }
}
final class UIGraphicsImageRendererFormat {
    var scale: CGFloat = 1
    var opaque = false
    init() {}
    static func `default`() -> UIGraphicsImageRendererFormat { .init() }
}
final class UIGraphicsImageRendererContext { var cgContext: CGContext { fatalError("not available on macOS") } }
final class UIGraphicsImageRenderer {
    init(size: CGSize, format: UIGraphicsImageRendererFormat) {}
    init(size: CGSize) {}
    func image(actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage { fatalError("not available on macOS") }
}
final class UIScreen { var bounds: CGRect = .zero }
final class UIWindowScene: NSObject { var screen = UIScreen() }
final class UIApplication {
    static let shared = UIApplication(); var connectedScenes: Set<NSObject> = []
    func beginBackgroundTask(withName: String?, expirationHandler: (@MainActor @Sendable () -> Void)?) -> UIBackgroundTaskIdentifier { .invalid }
    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {}
}
struct UIBackgroundTaskIdentifier: Equatable { static let invalid = UIBackgroundTaskIdentifier() }
extension Image { init(uiImage: UIImage) { self.init(systemName: "questionmark") } }

// iOS 26 (newer than the macOS SDK here). Marked with the macOS release of the same year, so a use that isn't
// inside `if #available(iOS 26, *)` fails the check, as it would for the app's minimum iOS version.
@available(macOS 26, *)
struct Glass { static var regular: Glass { Glass() } }
@available(macOS 26, *)
extension View { func glassEffect<S: Shape>(_ glass: Glass, in shape: S) -> some View { self } }

// Full-screen covers (iOS): a sheet on macOS
extension View {
    func fullScreenCover<Content: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                        @ViewBuilder content: @escaping () -> Content) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
    }
}

// UIKit's system colours (a few) and SwiftUI's Color(uiColor:)
extension NSColor {
    static var systemBackground: NSColor { .windowBackgroundColor }
    static var secondarySystemGroupedBackground: NSColor { .controlBackgroundColor }
}
extension Color { init(uiColor: NSColor) { self.init(nsColor: uiColor) } }

// Inline navigation titles (iOS)
enum NavigationBarItem { enum TitleDisplayMode { case automatic, inline, large } }
extension View { func navigationBarTitleDisplayMode(_ mode: NavigationBarItem.TitleDisplayMode) -> some View { self } }
