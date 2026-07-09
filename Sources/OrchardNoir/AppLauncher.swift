import AppKit
import SpriteKit

@main
struct OrchardNoirApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()

        application.setActivationPolicy(.regular)
        application.delegate = delegate
        delegate.installMainMenu(for: application)
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let contentSize = NSSize(width: 1_280, height: 800)
        let contentRect = NSRect(origin: .zero, size: contentSize)
        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        window.title = "Orchard Noir"
        window.contentMinSize = NSSize(width: 960, height: 600)
        window.backgroundColor = NSColor(
            calibratedRed: 0.025,
            green: 0.035,
            blue: 0.055,
            alpha: 1
        )
        window.animationBehavior = .documentWindow
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.tabbingMode = .disallowed
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        window.center()

        let spriteView = SKView(frame: contentRect)
        spriteView.autoresizingMask = [.width, .height]
        spriteView.preferredFramesPerSecond = 60
        spriteView.ignoresSiblingOrder = true
        spriteView.shouldCullNonVisibleNodes = true

        let scene = GameScene(size: contentSize)
        scene.scaleMode = .resizeFill
        spriteView.presentScene(scene)

        window.contentView = spriteView
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(spriteView)
        self.window = window

        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag {
            window?.makeKeyAndOrderFront(nil)
        }
        sender.activate(ignoringOtherApps: true)
        return true
    }

    func installMainMenu(for application: NSApplication) {
        let menuBar = NSMenu()

        let applicationMenu = NSMenu(title: "Orchard Noir")
        applicationMenu.addItem(
            item(
                title: "About Orchard Noir",
                action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                keyEquivalent: ""
            )
        )
        applicationMenu.addItem(.separator())

        let servicesMenu = NSMenu(title: "Services")
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        servicesItem.submenu = servicesMenu
        applicationMenu.addItem(servicesItem)
        application.servicesMenu = servicesMenu

        applicationMenu.addItem(.separator())
        applicationMenu.addItem(
            item(
                title: "Hide Orchard Noir",
                action: #selector(NSApplication.hide(_:)),
                keyEquivalent: "h"
            )
        )
        applicationMenu.addItem(
            item(
                title: "Hide Others",
                action: #selector(NSApplication.hideOtherApplications(_:)),
                keyEquivalent: "h",
                modifiers: [.command, .option]
            )
        )
        applicationMenu.addItem(
            item(
                title: "Show All",
                action: #selector(NSApplication.unhideAllApplications(_:)),
                keyEquivalent: ""
            )
        )
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(
            item(
                title: "Quit Orchard Noir",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )

        let applicationMenuItem = NSMenuItem(title: "Orchard Noir", action: nil, keyEquivalent: "")
        applicationMenuItem.submenu = applicationMenu
        menuBar.addItem(applicationMenuItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(
            item(
                title: "Close Window",
                action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"
            )
        )
        windowMenu.addItem(.separator())
        windowMenu.addItem(
            item(
                title: "Minimize",
                action: #selector(NSWindow.performMiniaturize(_:)),
                keyEquivalent: "m"
            )
        )
        windowMenu.addItem(
            item(
                title: "Zoom",
                action: #selector(NSWindow.performZoom(_:)),
                keyEquivalent: ""
            )
        )
        windowMenu.addItem(.separator())
        windowMenu.addItem(
            item(
                title: "Enter Full Screen",
                action: #selector(NSWindow.toggleFullScreen(_:)),
                keyEquivalent: "f",
                modifiers: [.command, .control]
            )
        )

        let windowMenuItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        menuBar.addItem(windowMenuItem)
        application.windowsMenu = windowMenu
        application.mainMenu = menuBar
    }

    private func item(
        title: String,
        action: Selector?,
        keyEquivalent: String,
        modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        menuItem.keyEquivalentModifierMask = modifiers
        return menuItem
    }
}
