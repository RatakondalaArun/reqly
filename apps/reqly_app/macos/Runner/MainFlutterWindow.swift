import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    // Until Flutter draws its first frame, show the launch screen's background
    // (RqColors bg, light or dark from the system) instead of white.
    let launchBackground = NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0x0C / 255.0, green: 0x0E / 255.0, blue: 0x11 / 255.0, alpha: 1)
        : NSColor(srgbRed: 0xF3 / 255.0, green: 0xF4 / 255.0, blue: 0xF6 / 255.0, alpha: 1)
    }
    flutterViewController.backgroundColor = launchBackground
    self.backgroundColor = launchBackground
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
