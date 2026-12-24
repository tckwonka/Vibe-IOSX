// VibeDesk, Apache-2.0.
import UIKit
import GameController

/// Echte Maus oder echtes Trackpad am iPhone, ueber USB oder Bluetooth.
///
/// iOS zeigt Mauszeiger auf dem iPhone nur mit AssistiveTouch und nie auf dem Monitor. Rohe Bewegungen liefert GameController.
final class MouseInput {
    private(set) static var lastUse: TimeInterval = 0
    private static var lastMove: TimeInterval = 0

    func start() {
        let n = NotificationCenter.default
        n.addObserver(forName: .GCMouseDidConnect, object: nil, queue: .main) { [weak self] x in
            if let m = x.object as? GCMouse { self?.hook(m) }
            Desk.shared.phone?.modeChanged()
        }
        n.addObserver(forName: .GCMouseDidDisconnect, object: nil, queue: .main) { _ in Desk.shared.phone?.modeChanged() }
        GCMouse.mice().forEach(hook)
    }
    /// AssistiveTouch macht aus Mausklicks zusaetzlich Beruehrungen. Kurz nach einem Mausereignis zaehlen sie nicht.
    static var isRecent: Bool { CACurrentMediaTime() - lastUse < 0.4 }

    private func hook(_ m: GCMouse) {
        m.handlerQueue = .main
        guard let i = m.mouseInput else { return }
        i.mouseMovedHandler = { _, dx, dy in
            let now = CACurrentMediaTime(), t = min(0.05, now - Self.lastMove)
            Self.lastMove = now; Self.lastUse = now
            guard Desk.shared.hasMonitor else { return }
            Desk.shared.movePointer(by: Acceleration.apply(CGPoint(x: CGFloat(dx), y: CGFloat(-dy)), interval: t, speed: Prefs.speed * 0.75))
        }
        func bind(_ b: GCControllerButtonInput?, _ which: PointerButton) {
            b?.pressedChangedHandler = { _, _, down in
                Self.lastUse = CACurrentMediaTime()
                guard Desk.shared.hasMonitor else { return }
                down ? Desk.shared.press(which) : Desk.shared.release(which)
            }
        }
        bind(i.leftButton, .left); bind(i.rightButton, .right); bind(i.middleButton, .middle)
        i.scroll.valueChangedHandler = { _, x, y in
            Self.lastUse = CACurrentMediaTime()
            let s: CGFloat = Prefs.naturalScroll ? -14 : 14
            Desk.shared.scroll(CGPoint(x: CGFloat(x) * s, y: CGFloat(y) * s))
        }
    }
}
