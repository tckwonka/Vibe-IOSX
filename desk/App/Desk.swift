// VibeDesk, Apache-2.0.
import UIKit
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        try? FileManager.default.contentsOfDirectory(at: FileStore.temporary, includingPropertiesForKeys: nil).forEach { try? FileManager.default.removeItem(at: $0) }
        return true
    }
}

final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: scene), phone = PhoneController()
        Desk.shared.phone = phone
        w.rootViewController = phone; w.makeKeyAndVisible(); window = w
        Desk.shared.start()
        receive(options.urlContexts)
    }
    func scene(_ scene: UIScene, openURLContexts c: Set<UIOpenURLContext>) { receive(c) }
    private func receive(_ c: Set<UIOpenURLContext>) {
        let new = FileStore.importing(c.map(\.url).filter(\.isFileURL), to: FileStore.downloads)
        // iOS legt geteilte Dateien vorher in "Inbox" ab
        for u in c.map(\.url) where u.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: u) }
        for u in new { FilesContent.open(u, in: Desk.shared.desktop) }
    }
    func sceneWillResignActive(_ scene: UIScene) { Desk.shared.save() }
    func sceneDidEnterBackground(_ scene: UIScene) { Desk.shared.save() }
    func sceneDidBecomeActive(_ scene: UIScene) { Desk.shared.phone?.takeKeyboard(); FileStore.changed() }
}

/// Der Monitor. Er zeigt nur, Eingaben nimmt iOS dort nicht an.
final class MonitorSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    let host = UIView()
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        scene.screen.overscanCompensation = .none
        let w = UIWindow(windowScene: scene), c = MonitorController()
        c.view = host; host.backgroundColor = .black
        c.onLayout = { Desk.shared.layoutHost() }
        w.rootViewController = c; w.isHidden = false; window = w // nicht "key", die Tastatur bleibt am iPhone
        Desk.shared.monitorConnected(self)
    }
    func sceneDidDisconnect(_ scene: UIScene) { Desk.shared.monitorDisconnected(self); window = nil }
}
private final class MonitorController: UIViewController {
    var onLayout: (() -> Void)?
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); onLayout?() }
}

/// Verbindet iPhone, Monitor und Desktop.
final class Desk: NSObject {
    static let shared = Desk()
    let desktop = DesktopView(frame: CGRect(x: 0, y: 0, width: 1280, height: 800))
    weak var phone: PhoneController?
    /// iOS meldet einen neuen Monitor manchmal, bevor der alte abgemeldet ist. Es gilt immer der zuletzt gekommene.
    private var monitors: [MonitorSceneDelegate] = []
    var hasMonitor: Bool { !monitors.isEmpty }
    private(set) var isStarted = false
    private var clicks = ClickCounter()
    private let mouse = MouseInput()
    private let sessionURL = FileStore.support.appendingPathComponent("Sitzung.json")

    func start() {
        phone?.modeChanged(); layoutHost()
        guard !isStarted else { return }
        isStarted = true
        WebHub.shared.onFullscreen = { [weak self] w, on in
            guard let self, let c = self.desktop.contents(BrowserContent.self).first(where: { $0.tabs.contains { $0.surface.webView === w } }) else { return }
            self.desktop.setFullscreen(c.windowID, on)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(copied), name: UIPasteboard.changedNotification, object: nil)
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in if UIApplication.shared.applicationState == .active { self?.phone?.renewMonitorIfMissed() } }
        mouse.start(); WebHub.shared.updateRules()
        // Musik und Videos aus dem Browser laufen weiter, wenn das iPhone gesperrt oder eine andere App vorn ist
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        #if DEBUG
        if SelfTest.isRequested { SelfTest.run(); return }
        #endif
        desktop.restore(try? Data(contentsOf: sessionURL))
    }
    func save() { if isStarted, let d = desktop.save() { try? d.write(to: sessionURL, options: .atomic) } }

    // MARK: Monitor

    func monitorConnected(_ m: MonitorSceneDelegate) { monitors.append(m); modeChanged() }
    func monitorDisconnected(_ m: MonitorSceneDelegate) { monitors.removeAll { $0 === m }; modeChanged() }
    private func modeChanged() {
        UIApplication.shared.isIdleTimerDisabled = hasMonitor // sonst sperrt sich das iPhone und der Monitor wird dunkel
        endLending()
        phone?.modeChanged(); layoutHost(); save()
    }
    /// Haengt den Desktop in den richtigen Bildschirm und passt die Groesse an.
    func layoutHost() {
        guard let host = monitors.last?.host ?? phone?.desktopHost else { return }
        let size = host.bounds.size
        guard size.width > 10, size.height > 10 else { return }
        // Auf dem iPhone wird verkleinert, damit normale Fenster Platz haben
        let scale = hasMonitor ? CGFloat(Prefs.scale) : min(1, max(0.5, max(size.width, size.height) / 1300))
        let logical = CGSize(width: (size.width / scale).rounded(), height: (size.height / scale).rounded())
        if desktop.superview !== host { host.addSubview(desktop) }
        desktop.transform = .identity
        if desktop.bounds.size != logical { desktop.bounds = CGRect(origin: .zero, size: logical) }
        desktop.transform = CGAffineTransform(scaleX: scale, y: scale)
        desktop.center = CGPoint(x: size.width / 2, y: size.height / 2)
        desktop.showsPointer = hasMonitor
    }

    // MARK: Eingaben

    var modifiers: Modifiers = []
    private var pressed: PointerButton?
    func press(_ b: PointerButton) {
        stopFling()
        guard pressed == nil else { return }
        pressed = b
        lastClicks = clicks.press(b, at: desktop.pointer, time: CACurrentMediaTime())
        desktop.send(PointerEvent(phase: .down, location: desktop.pointer, button: b, clicks: lastClicks, modifiers: modifiers))
    }
    private var lastClicks = 1
    func release(_ b: PointerButton) {
        guard pressed == b else { return }
        pressed = nil
        desktop.send(PointerEvent(phase: .up, location: desktop.pointer, button: b, clicks: lastClicks, modifiers: modifiers))
    }
    func click(_ b: PointerButton = .left) { press(b); release(b) }
    func movePointer(by d: CGPoint) { desktop.movePointer(by: d, modifiers: modifiers) }
    func movePointer(to p: CGPoint) { desktop.send(PointerEvent(phase: .move, location: p, modifiers: modifiers)) }
    func scroll(_ d: CGPoint) { desktop.scroll(d, modifiers: modifiers) }

    // Nachlauf beim Scrollen mit dem Finger
    private var flingLink: CADisplayLink?, flingSpeed = CGPoint.zero
    func fling(_ v: CGPoint) {
        stopFling()
        guard hypot(v.x, v.y) > 120 else { return }
        flingSpeed = v
        flingLink = CADisplayLink(target: self, selector: #selector(flingStep)); flingLink?.add(to: .main, forMode: .common)
    }
    @objc private func flingStep(_ l: CADisplayLink) {
        let t = CGFloat(l.targetTimestamp - l.timestamp), f = CGFloat(pow(0.06, Double(t)))
        scroll(CGPoint(x: flingSpeed.x * t, y: flingSpeed.y * t))
        flingSpeed = CGPoint(x: flingSpeed.x * f, y: flingSpeed.y * f)
        if hypot(flingSpeed.x, flingSpeed.y) < 25 { stopFling() }
    }
    func stopFling() { flingLink?.invalidate(); flingLink = nil }

    /// Welche Taste das Zeichen erzeugt hat. Manche Webseiten brauchen das.
    var lastKey: (text: String, code: String) = ("", "")
    func lastCode(for s: String) -> String { lastKey.text == s ? lastKey.code : "" }

    // MARK: Zwischenablage

    /// Zuletzt hier kopierte Texte. Nur im Arbeitsspeicher, denn darunter kann ein Passwort sein.
    private(set) var clips: [String] = []
    /// iOS meldet das nur, wenn unsere App selbst kopiert hat. Lesen loest dann keine Rueckfrage aus.
    @objc private func copied() {
        guard UIPasteboard.general.hasStrings, let s = UIPasteboard.general.string, !s.isEmpty, s.utf16.count < 200_000 else { return }
        clips.removeAll { $0 == s }; clips.insert(s, at: 0); if clips.count > 15 { clips.removeLast() }
    }
    func clearClips() { clips = [] }

    // MARK: Austausch mit dem iPhone

    private weak var lent: WebSurface?
    func lendToPhone(_ s: WebSurface) {
        guard let phone, !s.isLent else { return }
        endLending(); lent = s
        phone.showPage(s.lend())
    }
    func endLending() { guard let s = lent else { return }; lent = nil; phone?.hidePage(); s.takeBack() }

    func share(_ items: [Any]) {
        guard let phone else { return }
        let c = UIActivityViewController(activityItems: items, applicationActivities: nil)
        c.popoverPresentationController?.sourceView = phone.view; c.popoverPresentationController?.sourceRect = CGRect(x: phone.view.bounds.midX, y: phone.view.bounds.midY, width: 1, height: 1)
        phone.show(c); hintAtPhone()
    }
    private func hintAtPhone() { if hasMonitor { desktop.say("Weiter geht es auf dem iPhone.") } }
    private var pickerDone: (([URL]) -> Void)?
    func importFiles(to dir: URL) {
        let c = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        c.allowsMultipleSelection = true; c.delegate = self
        pickerDone = { [weak self] u in let n = FileStore.importing(u, to: dir).count; if n > 0 { self?.desktop.say(n == 1 ? "Datei geholt." : "\(n) Dateien geholt.") } }
        phone?.show(c); hintAtPhone()
    }
    func addFolder() {
        let c = UIDocumentPickerViewController(forOpeningContentTypes: [.folder]); c.delegate = self
        pickerDone = { $0.first.map(FileStore.addFolder) }
        phone?.show(c); hintAtPhone()
    }
    private var photoTarget = FileStore.documents
    func importPhotos(to dir: URL) {
        var p = PHPickerConfiguration(); p.selectionLimit = 0
        photoTarget = dir
        let c = PHPickerViewController(configuration: p); c.delegate = self
        phone?.show(c); hintAtPhone()
    }
}

extension Desk: UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { pickerDone?(urls); pickerDone = nil; phone?.takeKeyboard() }
    func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { pickerDone = nil; phone?.takeKeyboard() }
    func picker(_ c: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        c.dismiss(animated: true) { [weak self] in self?.phone?.takeKeyboard() }
        let dir = photoTarget
        for r in results {
            guard let type = r.itemProvider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true || UTType($0)?.conforms(to: .movie) == true }) else { continue }
            r.itemProvider.loadFileRepresentation(forTypeIdentifier: type) { u, _ in
                guard let u else { return }
                // Die Datei gilt nur bis zum Ende dieses Aufrufs
                let tmp = FileStore.temporary.appendingPathComponent(UUID().uuidString, isDirectory: true), to = tmp.appendingPathComponent(u.lastPathComponent)
                try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
                guard (try? FileManager.default.copyItem(at: u, to: to)) != nil else { return }
                DispatchQueue.main.async { _ = FileStore.importing([to], to: dir); try? FileManager.default.removeItem(at: tmp) }
            }
        }
    }
}
