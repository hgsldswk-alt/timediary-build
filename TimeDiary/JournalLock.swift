import SwiftUI
import UIKit

struct JournalLockCover: UIViewRepresentable {
    let visible: Bool
    let canUnlock: Bool
    let needsPasscode: Bool
    let unlock: () -> Void

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {
        view.visible = visible
        view.canUnlock = canUnlock
        view.needsPasscode = needsPasscode
        view.unlock = unlock
        view.updateCover()
    }

    final class Anchor: UIView {
        var visible = false
        var canUnlock = false
        var needsPasscode = false
        var unlock: () -> Void = {}
        private var cover: UIWindow?
        private var host: UIHostingController<JournalLockScreen>?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updateCover()
        }

        func updateCover() {
            guard let window, let scene = window.windowScene, visible else {
                cover?.isHidden = true
                window?.accessibilityElementsHidden = false
                cover = nil
                host = nil
                return
            }
            let screen = JournalLockScreen(canUnlock: canUnlock, needsPasscode: needsPasscode, unlock: unlock)
            if let host {
                host.rootView = screen
            } else {
                let overlay = UIWindow(windowScene: scene)
                overlay.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
                let controller = UIHostingController(rootView: screen)
                controller.view.backgroundColor = .clear
                controller.view.accessibilityViewIsModal = true
                overlay.rootViewController = controller
                window.endEditing(true)
                window.accessibilityElementsHidden = true
                overlay.isHidden = false
                cover = overlay
                host = controller
            }
        }
    }
}

private struct JournalLockScreen: View {
    let canUnlock: Bool
    let needsPasscode: Bool
    let unlock: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThickMaterial).ignoresSafeArea()
            Theme.cream.opacity(0.94).ignoresSafeArea()
            VStack(spacing: 14) {
                JournalIcon(symbol: "lock.shield.fill")
                Text(L.t("journal.lock.title")).font(.title2.weight(.bold))
                if needsPasscode {
                    Text(L.t("journal.lock.unavailable")).font(.footnote).multilineTextAlignment(.center)
                }
                if canUnlock {
                    Button(action: unlock) {
                        Label(L.t("journal.lock.open"), systemImage: "lock.open")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                            .background(Theme.chocolate, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(.white)
                    }
                    .accessibilityIdentifier("journal.lock.open")
                }
            }
            .foregroundStyle(Theme.chocolate)
            .frame(maxWidth: 258)
            .card(.white)
            .padding(32)
        }
    }
}
