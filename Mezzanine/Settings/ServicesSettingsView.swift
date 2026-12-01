import SwiftUI
import MezzanineKit

/// Settings ▸ Services: the optional services of the Plex profile in use. One row each with its
/// state in words, an on/off switch and Edit…; Add Service… opens the kind's sheet.
struct ServicesSettingsView: View {
    @Environment(ServiceRegistry.self) private var registry
    @Environment(SessionStore.self) private var session
    @State private var editing: SheetTarget?

    enum SheetTarget: Identifiable {
        case add(ServiceKind)
        case edit(ServiceConfig)
        var id: String {
            switch self {
            case .add(let kind): "add-\(kind.rawValue)"
            case .edit(let config): config.id.uuidString
            }
        }
        var kind: ServiceKind {
            switch self {
            case .add(let kind): kind
            case .edit(let config): config.kind
            }
        }
        var config: ServiceConfig? { if case .edit(let c) = self { c } else { nil } }
    }

    private func addable(_ capability: ServiceKind.Capability) -> [ServiceKind] {
        ServiceKind.allCases.filter { kind in
            kind.capabilities.contains(capability) && !registry.services.contains { $0.kind == kind }
        }
    }

    var body: some View {
        Form {
            section(.scrobble, header: "Listening history",
                    footer: "Songs you listen to for half their length, or four minutes, are sent with their title, artist, album, length and when you played them. Each service belongs to the Plex profile in use (\(session.account?.displayName ?? "none")), and its key stays in your Keychain.")
            section(.discovery, header: "Discovery",
                    footer: "Aurral adds Music ▸ Discover: recommendations from your taste, charts, 30-second previews and album requests.")
            section(.listeningStats, header: "Stats",
                    footer: "Music ▸ Stats counts your Plex server’s history. Tautulli adds the real time you listened, pauses and skips left out. Only this profile’s history is read.")
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            Text("Mezzanine works with Plex alone. Services are optional extras.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .sheet(item: $editing) { target in
            switch target.kind {
            case .listenBrainz: ListenBrainzSheet(existing: target.config)
            case .lastFM: LastFMSheet(existing: target.config)
            case .tautulli, .aurral: AddressKeySheet(kind: target.kind, existing: target.config)
            }
        }
        // Again when the profile arrives or changes: its services and counts differ.
        .task(id: registry.profileID) {
            await registry.scrobbles.refreshCounts()
            // A profile switched to since launch hasn't had its services checked.
            if registry.services.contains(where: { $0.enabled && registry.lastChecked[$0.id] == nil }) {
                await registry.checkAll()
            }
            #if DEBUG
            registry.seedForPreviewIfAsked()
            if registry.profileID != nil, editing == nil,
               let kind = UserDefaults.standard.string(forKey: "ServicesSheet").flatMap(ServiceKind.init(rawValue:)) {
                editing = registry.services.first { $0.kind == kind }.map { .edit($0) } ?? .add(kind)
            }
            #endif
        }
    }
}

extension ServicesSettingsView {
    @ViewBuilder func section(_ capability: ServiceKind.Capability, header: String, footer: String) -> some View {
        let rows = registry.services.filter { $0.kind.capabilities.contains(capability) }
        let kinds = addable(capability)
        Section {
            if rows.isEmpty {
                Text("No services added")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(rows) { config in
                    ServiceRow(config: config) { editing = .edit(config) }
                }
            }
            if kinds.count == 1, let kind = kinds.first {
                Button("Add \(kind.name)…") { editing = .add(kind) }
                    .disabled(registry.profileID == nil)
            } else if !kinds.isEmpty {
                Menu("Add Service…") {
                    ForEach(kinds) { kind in
                        Button(kind.name) { editing = .add(kind) }
                    }
                }
                .disabled(registry.profileID == nil)
                .fixedSize()
            }
        } header: {
            Text(header)
        } footer: {
            Text(footer)
        }
    }
}

private struct ServiceRow: View {
    @Environment(ServiceRegistry.self) private var registry
    let config: ServiceConfig
    let edit: () -> Void

    var body: some View {
        let health = registry.health(of: config.id)
        LabeledContent {
            HStack(spacing: 12) {
                Toggle(config.kind.scrobbles ? "Send listens to \(config.kind.name)" : "Use \(config.kind.name)", isOn: Binding(
                    get: { registry.config(config.id)?.enabled ?? false },
                    set: { registry.setEnabled(config.id, $0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                Button("Edit…", action: edit)
                    .accessibilityLabel("Edit \(config.kind.name)")
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                StatusDot(health: health, enabled: config.enabled)
                VStack(alignment: .leading, spacing: 2) {
                    Text(config.kind.name)
                    Text(detail(health))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func detail(_ health: ServiceHealth) -> String {
        guard config.enabled else { return "Off" }
        var parts = [health.label]
        if config.kind.allowsCustomAddress, config.baseURL != nil { parts.append(config.displayAddress) }
        let waiting = registry.waiting[config.id] ?? 0
        if waiting > 0 { parts.append(waiting == 1 ? "1 listen waiting" : "\(waiting) listens waiting") }
        if let sent = registry.lastSent[config.id] {
            parts.append("last sent " + sent.formatted(.relative(presentation: .named)))
        }
        return parts.joined(separator: " · ")
    }
}

/// The state's colour; the words next to it say the same, so colour is never the only cue.
private struct StatusDot: View {
    let health: ServiceHealth
    let enabled: Bool

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            .accessibilityHidden(true)
    }

    private var color: Color {
        guard enabled else { return .secondary.opacity(0.5) }
        switch health {
        case .connected: return .green
        case .unknown, .checking: return .secondary
        case .unreachable: return .orange
        case .keyRefused, .behindSignInPage, .failed: return .red
        }
    }
}

// MARK: - ListenBrainz

/// ListenBrainz: the user token, and an optional address for a self-hosted server that speaks
/// its API. Edits are a draft until Save; Check tries the draft.
struct ListenBrainzSheet: View {
    @Environment(ServiceRegistry.self) private var registry
    @Environment(\.dismiss) private var dismiss
    let existing: ServiceConfig?

    @State private var token = ""
    @State private var address = ""
    @State private var checking = false
    @State private var result: (ok: Bool, message: String)?
    @State private var checkedUser: String?
    @State private var saveError: String?
    @State private var confirmRemove = false
    @State private var loaded = false
    @FocusState private var tokenFocused: Bool

    private var trimmedToken: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedAddress: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var parsedAddress: URL? { ServiceConfig.parseAddress(trimmedAddress) }
    private var addressInvalid: Bool { !trimmedAddress.isEmpty && parsedAddress == nil }
    private var base: URL? { trimmedAddress.isEmpty ? ServiceKind.listenBrainz.defaultBaseURL : parsedAddress }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    SecureField("User token", text: $token, prompt: Text("Required"))
                        .focused($tokenFocused)
                    TextField("Server", text: $address, prompt: Text("api.listenbrainz.org"))
                        .autocorrectionDisabled()
                } header: {
                    Text("ListenBrainz")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Copy the user token from your ListenBrainz settings. Leave Server empty for listenbrainz.org, or give the address of a server that speaks its API (Maloja: …/apis/listenbrainz). Kept in your Keychain.")
                        if addressInvalid {
                            Label("That isn’t a web address.", systemImage: "exclamationmark.triangle")
                        }
                        Link("Get Your Token", destination: URL(string: "https://listenbrainz.org/settings/")!)
                    }
                }
            }
            .formStyle(.grouped)
            SheetButtons(checking: checking, result: result, saveError: saveError,
                         canCheck: !trimmedToken.isEmpty && !addressInvalid,
                         canSave: !trimmedToken.isEmpty && !addressInvalid,
                         removable: existing != nil, kindName: "ListenBrainz",
                         confirmRemove: $confirmRemove,
                         check: { Task { await check() } }, save: save, remove: remove)
        }
        .frame(width: 520)
        .frame(minHeight: 320)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existing {
                token = registry.secret(existing.id) ?? ""
                address = existing.baseURL?.absoluteString ?? ""
            }
            tokenFocused = true
        }
        .onChange(of: [token, address]) { result = nil; checkedUser = nil; saveError = nil }
    }

    private func check() async {
        guard let base else { return }
        checking = true
        let asked = (trimmedToken, trimmedAddress)
        let answer: (Bool, String)
        var user: String?
        do {
            user = try await ListenBrainzClient(base: base, token: asked.0).check()
            answer = (true, user.map { "Signed in as \($0)." } ?? "The token works.")
        } catch {
            answer = (false, ServiceHealth(error).label + ".")
        }
        checking = false
        // Edited while checking: the answer is about the old entries.
        guard asked == (trimmedToken, trimmedAddress) else { return }
        result = answer
        checkedUser = user
        AccessibilityNotification.Announcement(answer.1).post()
    }

    private func save() {
        guard let profile = existing?.plexUserID ?? registry.profileID else { return }
        var config = existing ?? ServiceConfig(kind: .listenBrainz, plexUserID: profile)
        config.baseURL = trimmedAddress.isEmpty ? nil : parsedAddress
        if let checkedUser { config.userName = checkedUser }
        do {
            try registry.save(config, secret: trimmedToken)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func remove() {
        if let existing { registry.remove(existing.id) }
        dismiss()
    }
}

// MARK: - Address and key (Tautulli, Aurral)

/// A service reached at an address of the person's own with an API key (Tautulli, Aurral). Edits
/// are a draft until Save; Check tries the draft.
struct AddressKeySheet: View {
    @Environment(ServiceRegistry.self) private var registry
    @Environment(\.dismiss) private var dismiss
    let kind: ServiceKind
    let existing: ServiceConfig?

    @State private var key = ""
    @State private var address = ""
    @State private var checking = false
    @State private var result: (ok: Bool, message: String)?
    @State private var checkedUser: String?
    @State private var saveError: String?
    @State private var confirmRemove = false
    @State private var loaded = false
    @FocusState private var addressFocused: Bool

    private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedAddress: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var parsedAddress: URL? { ServiceConfig.parseAddress(trimmedAddress) }
    private var addressInvalid: Bool { !trimmedAddress.isEmpty && parsedAddress == nil }
    private var ready: Bool { parsedAddress != nil && !trimmedKey.isEmpty }

    private var addressPrompt: String {
        kind == .aurral ? "https://aurral.example.com" : "http://192.168.1.20:8181"
    }

    private var footer: String {
        switch kind {
        case .aurral:
            "Use your own key from Aurral ▸ Settings ▸ Profile ▸ API access (the instance’s admin key can’t see your recommendations). Requests you make here download albums through Aurral. The key stays in your Keychain."
        default:
            "The API key is in Tautulli ▸ Settings ▸ Web Interface ▸ API. If Tautulli sits behind a sign-in page, use its address on your network. Mezzanine only reads history. The key stays in your Keychain."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField("Server", text: $address, prompt: Text(addressPrompt))
                        .autocorrectionDisabled()
                        .focused($addressFocused)
                    SecureField("API key", text: $key, prompt: Text("Required"))
                } header: {
                    Text(kind.name)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(footer)
                        if addressInvalid {
                            Label("That isn’t a web address.", systemImage: "exclamationmark.triangle")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            SheetButtons(checking: checking, result: result, saveError: saveError,
                         canCheck: ready, canSave: ready,
                         removable: existing != nil, kindName: kind.name,
                         confirmRemove: $confirmRemove,
                         check: { Task { await check() } }, save: save, remove: remove)
        }
        .frame(width: 520)
        .frame(minHeight: 300)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existing {
                key = registry.secret(existing.id) ?? ""
                address = existing.baseURL?.absoluteString ?? ""
            }
            addressFocused = true
        }
        .onChange(of: [key, address]) { result = nil; checkedUser = nil; saveError = nil }
    }

    private func check() async {
        guard let base = parsedAddress else { return }
        checking = true
        let asked = (trimmedKey, trimmedAddress)
        let answer: (Bool, String)
        var user: String?
        do {
            switch kind {
            case .aurral:
                user = try await AurralClient(base: base, key: asked.0).check()
                answer = (true, user.map { "Signed in as \($0)." } ?? "Aurral answered.")
            default:
                _ = try await TautulliClient(base: base, key: asked.0).check()
                answer = (true, "Tautulli answered.")
            }
        } catch ServiceError.signInPage {
            // Authentik or another sign-in sits in front of this address; the API needs to reach the service itself.
            answer = (false, "A sign-in page answered. Use the service’s address on your network, or let its API past the sign-in.")
        } catch {
            answer = (false, ServiceHealth(error).label + ".")
        }
        checking = false
        guard asked == (trimmedKey, trimmedAddress) else { return }
        result = answer
        checkedUser = user
        AccessibilityNotification.Announcement(answer.1).post()
    }

    private func save() {
        guard let profile = existing?.plexUserID ?? registry.profileID, let url = parsedAddress else { return }
        var config = existing ?? ServiceConfig(kind: kind, plexUserID: profile)
        config.baseURL = url
        if let checkedUser { config.userName = checkedUser }
        do {
            try registry.save(config, secret: trimmedKey)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func remove() {
        if let existing { registry.remove(existing.id) }
        dismiss()
    }
}

// MARK: - Last.fm

/// Last.fm: the person's own API account (key and shared secret), then the sign-in page in the
/// browser. Mezzanine asks Last.fm for the session every few seconds while the page is open.
struct LastFMSheet: View {
    @Environment(ServiceRegistry.self) private var registry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let existing: ServiceConfig?

    @State private var apiKey = ""
    @State private var apiSecret = ""
    @State private var sessionKey: String?
    @State private var user: String?
    @State private var phase: Phase = .idle
    @State private var saveError: String?
    @State private var confirmRemove = false
    @State private var loaded = false
    @State private var waitTask: Task<Void, Never>?
    @FocusState private var keyFocused: Bool
    /// The key and secret the session key belongs to.
    @State private var signedInWith: [String]?

    enum Phase: Equatable {
        case idle
        case asking
        case waiting(URL)
        case failed(String)
    }

    private var trimmedKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedSecret: String { apiSecret.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField("API key", text: $apiKey, prompt: Text("Required"))
                        .autocorrectionDisabled()
                        .focused($keyFocused)
                    SecureField("Shared secret", text: $apiSecret, prompt: Text("Required"))
                } header: {
                    Text("Last.fm")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("If your Plex account is already connected to Last.fm, Plex scrobbles for you; adding it here counts each song twice.")
                            .foregroundStyle(.primary)
                        Text("Last.fm needs a free API account of your own: create one (any name and description), then paste its API key and shared secret here. Kept in your Keychain.")
                        Link("Create an API Account", destination: LastFMClient.apiAccountPage)
                    }
                }
                Section {
                    LabeledContent {
                        signInControl
                    } label: {
                        Text(signInTitle)
                        if let detail = signInDetail { Text(detail) }
                    }
                }
            }
            .formStyle(.grouped)
            SheetButtons(checking: false, result: nil, saveError: saveError, canCheck: false,
                         canSave: sessionKey != nil && !trimmedKey.isEmpty && !trimmedSecret.isEmpty,
                         removable: existing != nil, kindName: "Last.fm", confirmRemove: $confirmRemove,
                         check: nil, save: save, remove: remove)
        }
        .frame(width: 520)
        .frame(minHeight: 380)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existing {
                apiKey = existing.apiKey ?? ""
                apiSecret = registry.apiSecret(existing.id) ?? ""
                sessionKey = registry.secret(existing.id)
                user = existing.userName
                if sessionKey != nil { signedInWith = [trimmedKey, trimmedSecret] }
            }
            keyFocused = sessionKey == nil
        }
        .onChange(of: [trimmedKey, trimmedSecret]) { _, new in
            // A different API account needs its own sign-in.
            if let signedInWith, signedInWith != new {
                sessionKey = nil
                user = nil
                self.signedInWith = nil
                stopWaiting()
            }
        }
        .onDisappear { stopWaiting() }
    }

    private var signInTitle: String {
        if let user, sessionKey != nil { return "Signed in as \(user)" }
        switch phase {
        case .waiting: return "Waiting for Last.fm…"
        default: return "Not signed in"
        }
    }

    private var signInDetail: String? {
        switch phase {
        case .waiting: "Approve Mezzanine on the Last.fm page in your browser. This updates by itself."
        case .failed(let message): message
        default: sessionKey == nil ? "Opens Last.fm in your browser to approve Mezzanine." : nil
        }
    }

    @ViewBuilder private var signInControl: some View {
        switch phase {
        case .asking:
            ProgressView().controlSize(.small)
        case .waiting(let page):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Button("Open Page Again") { openURL(page) }
                Button("Cancel") { stopWaiting() }
            }
        default:
            Button(sessionKey == nil ? "Sign In with Last.fm…" : "Sign In Again…") { signIn() }
                .disabled(trimmedKey.isEmpty || trimmedSecret.isEmpty)
        }
    }

    private func signIn() {
        stopWaiting()
        saveError = nil
        phase = .asking
        let client = LastFMClient(apiKey: trimmedKey, secret: trimmedSecret)
        waitTask = Task {
            do {
                let asked = [trimmedKey, trimmedSecret]
                let (token, page) = try await client.requestToken()
                guard !Task.isCancelled else { return }
                phase = .waiting(page)
                openURL(page)
                // The token lasts an hour; asking every 3 s for 5 min is plenty.
                for _ in 0..<100 {
                    try await Task.sleep(for: .seconds(3))
                    switch try await client.session(for: token) {
                    case .signedIn(let name, let key):
                        sessionKey = key
                        user = name
                        signedInWith = asked
                        phase = .idle
                        AccessibilityNotification.Announcement("Signed in to Last.fm as \(name)").post()
                        return
                    case .waiting:
                        continue
                    case .expired:
                        phase = .failed("The sign-in expired. Try again.")
                        return
                    }
                }
                phase = .failed("Last.fm wasn’t approved in time. Try again.")
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                let health = ServiceHealth(error)
                phase = .failed(health == .keyRefused ? "Last.fm refused the API key or shared secret." : health.label + ".")
            }
        }
    }

    private func stopWaiting() {
        waitTask?.cancel()
        waitTask = nil
        if case .waiting = phase { phase = .idle }
        if phase == .asking { phase = .idle }
    }

    private func save() {
        guard let sessionKey, let profile = existing?.plexUserID ?? registry.profileID else { return }
        var config = existing ?? ServiceConfig(kind: .lastFM, plexUserID: profile)
        config.apiKey = trimmedKey
        config.userName = user
        do {
            try registry.save(config, secret: sessionKey, apiSecret: trimmedSecret)
            stopWaiting()
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func remove() {
        if let existing { registry.remove(existing.id) }
        dismiss()
    }
}

// MARK: - Shared

/// Check, its answer, Remove, Cancel and Save, as the subtitle source sheets lay them out.
private struct SheetButtons: View {
    let checking: Bool
    let result: (ok: Bool, message: String)?
    let saveError: String?
    let canCheck: Bool
    let canSave: Bool
    let removable: Bool
    let kindName: String
    @Binding var confirmRemove: Bool
    let check: (() -> Void)?
    let save: () -> Void
    let remove: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let check {
                Button("Check", action: check)
                    .disabled(!canCheck || checking)
                    .accessibilityHint("Asks the service whether the key works.")
            }
            if checking { ProgressView().controlSize(.small) }
            if let message = saveError ?? result?.message {
                let ok = saveError == nil && (result?.ok ?? false)
                Label(message, systemImage: ok ? "checkmark.circle" : "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(ok ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if removable {
                Button("Remove…", role: .destructive) { confirmRemove = true }
                    .confirmationDialog("Remove \(kindName)?", isPresented: $confirmRemove) {
                        Button("Remove", role: .destructive, action: remove)
                    } message: {
                        Text("Mezzanine forgets its key on this Mac and stops sending listens. Listens already sent stay on your profile; any still waiting are dropped.")
                    }
            }
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Save", action: save).keyboardShortcut(.defaultAction)
                .disabled(!canSave)
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
    }
}
