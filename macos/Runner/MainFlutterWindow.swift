import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    restoreOrCenter()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  /// Reprend la taille et la position de la dernière fermeture. Au premier
  /// lancement : 1100 × 760, au plus 85 % de l'écran, au centre.
  private func restoreOrCenter() {
    let name = "ClairemomixMainWindow"
    if !self.setFrameUsingName(name) {
      var size = NSSize(width: 1100, height: 760)
      if let visible = (self.screen ?? NSScreen.main)?.visibleFrame {
        size.width = min(size.width, visible.width * 0.85)
        size.height = min(size.height, visible.height * 0.85)
      }
      self.setFrame(NSRect(origin: self.frame.origin, size: size), display: true)
      self.center()
    }
    self.setFrameAutosaveName(name)
  }
}
