// PureDarwin Phone, Apache-2.0. Ergaenzung zu UTM, siehe NOTICE.
import SwiftUI

/// Haelt den Bildschirm des Gasts auf dem Monitor und macht das iPhone zu Trackpad und Tastatur.
///
/// UTM kennt dafuer schon das "Input Deck" gefaltet stehender Geraete. Solange ein externer
/// Bildschirm den Gast zeigt, bekommt das iPhone dasselbe Deck. Die VM haengt an keiner der
/// beiden Ansichten, deshalb laeuft sie beim An- und Abstecken weiter.
enum ExternalDisplayDeck {
    /// Anteil der Hoehe, den Trackpad oder Tastatur auf dem iPhone einnehmen.
    static let share: CGFloat = 0.8

    static func layout(for size: CGSize, isExternalShowingGuest: Bool) -> VMWindowState.InputDeckLayout? {
        guard isExternalShowingGuest, size.width > 0, size.height > 0 else {
            return nil
        }
        let top = (size.height * (1 - share)).rounded()
        return VMWindowState.InputDeckLayout(
            frame: CGRect(x: 0, y: top, width: size.width, height: size.height - top),
            fold: CGRect(x: 0, y: top, width: size.width, height: 0))
    }
}

struct ExternalDisplayDeckModifier: ViewModifier {
    let isInteractive: Bool
    @Binding var state: VMWindowState
    @EnvironmentObject private var session: VMSessionState

    private var isExternalShowingGuest: Bool {
        guard isInteractive, session.externalWindowBinding != nil, let external = session.externalWindowID,
              case .display = session.windowDeviceMap[external], case .display = state.device else {
            return false
        }
        return true
    }

    func body(content: Content) -> some View {
        content.background(GeometryReader { proxy in
            let layout = ExternalDisplayDeck.layout(for: proxy.size, isExternalShowingGuest: isExternalShowingGuest)
            Color.clear
                .onAppear {
                    // nach dem Falt-Deck von UTM, das beim Erscheinen "kein Deck" meldet
                    DispatchQueue.main.async { apply(layout) }
                }
                .onChange(of: layout) { apply($0) }
        })
        .overlay(alignment: .top) {
            // Der Gast steht auf dem Monitor. Ueber dem Trackpad bleibt nur Platz fuer die Werkzeugleiste.
            if isExternalShowingGuest, let layout = state.inputDeckLayout {
                Color.black.frame(height: layout.frame.minY).allowsHitTesting(false)
            }
        }
    }

    private func apply(_ layout: VMWindowState.InputDeckLayout?) {
        guard isInteractive, layout != state.inputDeckLayout else {
            return
        }
        let isNew = state.inputDeckLayout == nil && layout != nil
        state.setInputDeck(layout)
        if isNew {
            state.requestInputDeck(.touchpad)
        }
    }
}
