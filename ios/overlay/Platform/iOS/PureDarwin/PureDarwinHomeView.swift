// PureDarwin Phone, Apache-2.0. Ergaenzung zu UTM, siehe NOTICE.
import SwiftUI
import UniformTypeIdentifiers

/// Startansicht: einrichten, starten, zuruecksetzen. Die volle UTM-Oberflaeche bleibt unter "Erweitert".
@MainActor
struct PureDarwinHomeView: View {
    @EnvironmentObject private var data: UTMData
    @State private var profiles: [PureDarwinProfile] = []
    @State private var isImporterShown = false
    @State private var isAdvancedShown = false
    @State private var isResetShown = false
    @State private var progress: Double?
    @State private var importTask: Task<Void, Never>?
    @State private var message: String?
    @State private var isInstalled = false
    @State private var source: URL?
    @AppStorage("PDKeyboard") private var keyboard = "de"
    /// Der mitgelieferte Zustand ist eingerichtet und noch nicht benutzt
    @AppStorage("PDReadyStateFresh") private var isReadyStateFresh = false
    @ObservedObject private var exchange = PureDarwinExchangeModel.shared

    private var installer: PureDarwinInstaller {
        PureDarwinInstaller(documents: UTMData.defaultStorageUrl, resources: Bundle.main.resourceURL!)
    }

    private var guest: VMData? {
        data.virtualMachines.first { $0.pathUrl.lastPathComponent == PureDarwinInstaller.bundleName }
    }

    /// UTM speichert die laufende Sitzung beim Anhalten und beim Wechsel in den Hintergrund
    private var isSuspended: Bool {
        guest?.hasSuspendState ?? false
    }

    var body: some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "PDOriginal") {
            ContentView()
        } else {
            home
        }
        #else
        home
        #endif
    }

    private var home: some View {
        NavigationView {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PureDarwin").font(.largeTitle.bold()).accessibilityIdentifier("pd.title")
                        Text(!isInstalled ? "Noch nicht eingerichtet" : isReadyStateFresh ? "Eingerichtet und startbereit" : isSuspended ? "Sitzung ist gespeichert" : "Eingerichtet und startbereit")
                            .foregroundColor(.secondary).accessibilityIdentifier("pd.status")
                    }.padding(.vertical, 6)
                    if let progress = progress {
                        ProgressView(value: progress) { Text("PureDarwin wird eingerichtet") }
                        Button("Abbrechen", role: .cancel) { importTask?.cancel() }.accessibilityIdentifier("pd.cancel")
                    } else if isInstalled {
                        Button { start() } label: { Label(isSuspended && !isReadyStateFresh ? "Fortsetzen" : "Starten", systemImage: "play.fill").font(.headline) }
                            .disabled(guest == nil).accessibilityIdentifier("pd.start")
                    } else {
                        if let source = source {
                            Button { startImport(source) } label: { Label("Gefundenes Image einrichten", systemImage: "checkmark.circle").font(.headline) }
                                .accessibilityIdentifier("pd.setup")
                        }
                        Button { isImporterShown = true } label: { Label("Image auswählen", systemImage: "square.and.arrow.down").font(.headline) }
                            .accessibilityIdentifier("pd.import")
                    }
                } footer: {
                    if isInstalled {
                        Text(isReadyStateFresh ? "PureDarwin ist schon hochgefahren, gleich kommt der Schreibtisch." : isSuspended ? "Alles ist noch so, wie du es verlassen hast."
                                         : "Der Start dauert mehrere Minuten. Bis der Desktop erscheint, bleibt der Bildschirm schwarz.")
                    }
                }
                Section("Unterstütztes Image") {
                    ForEach(profiles) { profile in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(profile.name) \(profile.version)")
                            Text(profile.fileName).font(.caption).foregroundColor(.secondary)
                            Text(ByteCountFormatter.string(fromByteCount: profile.size, countStyle: .file)).font(.caption).foregroundColor(.secondary)
                        }.accessibilityElement(children: .combine).accessibilityIdentifier("pd.profile.\(profile.id)")
                    }
                }
                Section("Betriebsart") {
                    #if WITH_JIT
                    Label(Main.jitAvailable ? "Schnell (JIT aktiv)" : "JIT ist nicht aktiv. Starte die App über StikDebug.", systemImage: "bolt")
                    #else
                    Label("Ohne JIT. Startet immer, ist aber langsamer.", systemImage: "tortoise")
                    #endif
                }.accessibilityIdentifier("pd.engine")
                Section {
                    Picker("Tastatur im Gast", selection: $keyboard) {
                        Text("Deutsch").tag("de")
                        Text("US-Englisch").tag("us")
                    }.accessibilityIdentifier("pd.keyboard")
                } footer: {
                    Text("Muss zur Einstellung im PureDarwin-Desktop passen. Das @ liegt auf der rechten Wahltaste + L.")
                }
                if isInstalled {
                    Section("Dateien und Text austauschen") {
                        Button { exchange.copySetup() } label: { Label("Kopplungsbefehl kopieren", systemImage: "link") }
                            .accessibilityIdentifier("pd.pair")
                        if let pairing = exchange.pairing {
                            Text(verbatim: pairing.command()).font(.system(.body, design: .monospaced)).accessibilityIdentifier("pd.command")
                            Text("Gilt eine Stunde. Du kannst ihn auch von Hand tippen.").font(.footnote).foregroundColor(.secondary)
                        }
                        Text("Einmal nötig: PureDarwin starten, dort ein Terminal öffnen, über der Bildschirmtastatur auf Einfügen tippen, warten, bis der Befehl ganz dasteht, und mit der Eingabetaste bestätigen. Danach zeigt der Befehl „iphone“ im Terminal, was möglich ist. Die Dateien liegen in „Dateien“ im Ordner „Austausch“ dieser App.")
                            .font(.footnote).foregroundColor(.secondary)
                        if !exchange.isRunning {
                            Label("Der Austausch ist gerade nicht erreichbar.", systemImage: "exclamationmark.triangle").accessibilityIdentifier("pd.exchange.off")
                        }
                    }
                }
                Section {
                    if isInstalled {
                        Button("Auf Auslieferungszustand zurücksetzen", role: .destructive) { isResetShown = true }
                            .disabled(progress != nil)
                            .accessibilityIdentifier("pd.reset")
                    }
                    Button("Erweiterte Einstellungen") {
                        UserDefaults.standard.set(false, forKey: "PDGermanGuest")
                        isAdvancedShown = true
                    }.accessibilityIdentifier("pd.advanced")
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .disabled(data.busy)
        .fileImporter(isPresented: $isImporterShown, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): startImport(url)
            case .failure(let error): message = error.localizedDescription
            }
        }
        .fullScreenCover(isPresented: $isAdvancedShown) {
            ZStack(alignment: .bottom) {
                ContentView().environmentObject(data)
                Button("Zurück zu PureDarwin") { isAdvancedShown = false }
                    .buttonStyle(.borderedProminent).padding().accessibilityIdentifier("pd.back")
            }
        }
        .alert("PureDarwin", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
        .confirmationDialog("Alle Dateien und Einstellungen in PureDarwin werden gelöscht. Das lässt sich nicht rückgängig machen.", isPresented: $isResetShown, titleVisibility: .visible) {
            Button("Zurücksetzen", role: .destructive) { reset() }
        }
        .task { exchange.activate(); await refresh() }
    }

    private func refresh() async {
        do {
            profiles = try PureDarwinInstaller.profiles(in: Bundle.main.resourceURL!)
        } catch {
            message = error.localizedDescription
        }
        isInstalled = installer.isInstalled
        source = installer.findSource(profiles: profiles)
        await data.listRefresh()
    }

    private func start() {
        guard let guest = guest else { return }
        UserDefaults.standard.set(keyboard == "de", forKey: "PDGermanGuest")
        data.run(vm: guest)
        guard isReadyStateFresh else { return }
        Task {
            // Laesst sich der mitgelieferte Zustand nicht laden, startet PureDarwin beim naechsten Mal ganz normal
            var wasStarting = false
            for _ in 0..<600 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                switch guest.state {
                case .stopped where wasStarting:
                    guest.registryEntry?.isSuspended = false
                    isReadyStateFresh = false
                    message = "Der Schnellstart hat nicht geklappt. Tippe noch einmal auf „Starten“, PureDarwin fährt dann normal hoch."
                    return
                case .started:
                    isReadyStateFresh = false
                    return
                case .stopped: break
                default: wasStarting = true
                }
            }
        }
    }

    /// Nach dem Einrichten und Zuruecksetzen liegt der mitgelieferte Zustand bereit, UTM behandelt ihn wie eine angehaltene Sitzung.
    private func useReadyState() {
        isReadyStateFresh = installer.hasReadyState(profiles: profiles)
        guest?.registryEntry?.isSuspended = isReadyStateFresh
    }

    private func startImport(_ url: URL) {
        let installer = self.installer, profiles = self.profiles
        progress = 0
        UIApplication.shared.isIdleTimerDisabled = true
        importTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                var last = 0.0
                try installer.install(from: url, profiles: profiles) { value in
                    guard value - last > 0.01 || value >= 1 else { return }
                    last = value
                    Task { @MainActor in if progress != nil { progress = value } }
                }
            }
            var isDone = false
            do {
                try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                isDone = true
            } catch is CancellationError {
                message = "Der Import wurde abgebrochen. Es wurde nichts verändert."
            } catch {
                message = error.localizedDescription
            }
            progress = nil
            importTask = nil
            UIApplication.shared.isIdleTimerDisabled = false
            await refresh()
            if isDone { useReadyState() }
        }
    }

    private func reset() {
        guard guest?.state ?? .stopped == .stopped else {
            message = "Bitte fahre PureDarwin zuerst herunter."
            return
        }
        let installer = self.installer, profiles = self.profiles
        progress = 0
        importTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                var last = 0.0
                try installer.resetSession(profiles: profiles) { value in
                    guard value - last > 0.01 else { return }
                    last = value
                    Task { @MainActor in if progress != nil { progress = value } }
                }
            }
            do {
                try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                useReadyState()  // der bisher gespeicherte Zustand gehoerte zur alten Sitzung
                exchange.renewToken()  // die Kopplung gehoerte zur alten Sitzung
                message = "PureDarwin ist zurückgesetzt."
            } catch is CancellationError {
                message = "Das Zurücksetzen wurde abgebrochen. Deine Sitzung ist unverändert."
            } catch {
                message = error.localizedDescription
            }
            progress = nil
            importTask = nil
        }
    }
}

/// Haelt den Austausch-Dienst am Laufen, solange die App im Vordergrund ist.
@MainActor
final class PureDarwinExchangeModel: ObservableObject {
    static let shared = PureDarwinExchangeModel()
    @Published private(set) var isRunning = true
    @Published private(set) var pairing: PureDarwinPairing?
    private var service: PureDarwinExchange?
    private var observer: NSObjectProtocol?

    private var token: String {
        if let saved = UserDefaults.standard.string(forKey: "PDExchangeToken") { return saved }
        let new = PureDarwinExchange.newToken()
        UserDefaults.standard.set(new, forKey: "PDExchangeToken")
        return new
    }

    func activate() {
        guard observer == nil else { return }
        restart()
        observer = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restart() }
        }
    }

    func renewToken() {
        UserDefaults.standard.removeObject(forKey: "PDExchangeToken")
        pairing = nil
        restart()
    }

    func copySetup() {
        let new = PureDarwinPairing()
        pairing = new
        service?.pairing = new
        UIPasteboard.general.string = new.command()
    }

    private func restart() {
        service?.stop()
        let folder = UTMData.defaultStorageUrl.appendingPathComponent(PureDarwinExchange.folderName, isDirectory: true)
        let service = PureDarwinExchange(folder: folder, token: token) { text in
            DispatchQueue.main.async { UIPasteboard.general.string = text }
        }
        service.pairing = pairing
        isRunning = service.start()
        self.service = service
    }
}
