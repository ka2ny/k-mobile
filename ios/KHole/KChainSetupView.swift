import SwiftUI
import CoreBluetooth
import ESPProvision

/// Setting up a k-chain (the companion board): this phone gives it your Wi-Fi over Bluetooth. The contract is
/// ka2ny/k-chain-os `k-moon/docs/phone-setup.md` (Espressif's Wi-Fi provisioning over BLE, Security 1):
///
/// 1. On its setup screen the board is a Bluetooth device named k-chain-XXXX and shows a six-digit code. The code is the
///    proof of possession: without it no session opens, so nothing nearby can pose as you.
/// 2. The board lists the networks it hears; you pick yours and type its password once; the board joins and leaves setup.
/// 3. Pairing with the computer stays on the board (its settings, k-hole, pair): the app never handles that PIN.
struct KChainSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var setup = KChainSetup()
    @State private var code = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                content.padding(.horizontal, 20)
            }
            .navigationTitle("k-chain").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("close") { dismiss() } } }
        }
        .foregroundStyle(Ink.text)
        .onDisappear { setup.stop() }
    }

    @ViewBuilder private var content: some View {
        switch setup.step {
        case .intro:
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 54, weight: .light)).foregroundStyle(Ink.accent)
                Text("set up a k-chain").font(.system(size: 28)).kerning(-0.6)
                Text("turn it on and keep it close. on first start its screen shows a six-digit code; later, setup is in its settings, wi-fi. this phone gives it your wi-fi.")
                    .font(.system(size: 16)).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                Spacer()
                Button { setup.search() } label: { Text("find it").frame(maxWidth: .infinity, minHeight: 54) }
                    .buttonStyle(GlassButton(primary: true))
            }
        case .working(let words):
            VStack(spacing: 18) { Spacer(); ProgressView().tint(Ink.accent).scaleEffect(1.3); Text(words).foregroundStyle(Ink.muted); Spacer() }
        case .boards(let names):
            VStack(alignment: .leading, spacing: 10) {
                Text("which one?").font(.system(size: 22)).padding(.top, 12)
                Text("more than one k-chain is in setup nearby. its name is on its screen.").font(.system(size: 14)).foregroundStyle(Ink.muted)
                ScrollView { VStack(spacing: 0) { ForEach(names, id: \.self) { name in row { setup.step = .code(name) } label: { Text(name) } } } }
            }
        case .code(let name, let problem):
            VStack(alignment: .leading, spacing: 16) {
                Text(name).font(.system(size: 22)).padding(.top, 12)
                note(problem)
                TextField("000000", text: $code)
                    .keyboardType(.numberPad).font(.system(size: 28).monospacedDigit()).padding(14)
                    .background(Ink.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel(Text("the code on its screen"))
                Text("type the six-digit code its screen shows.").font(.system(size: 13)).foregroundStyle(Ink.muted)
                Spacer()
                Button { setup.open(name, code: code); code = "" } label: { Text("connect").frame(maxWidth: .infinity, minHeight: 54) }
                    .buttonStyle(GlassButton(primary: true)).disabled(code.wholeMatch(of: #/[0-9]{6}/#) == nil)
            }
        case .networks(let problem):
            VStack(alignment: .leading, spacing: 10) {
                Text("its wi-fi").font(.system(size: 22)).padding(.top, 12)
                note(problem)
                Text("the networks the k-chain hears. pick your home network.").font(.system(size: 14)).foregroundStyle(Ink.muted)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(setup.networks, id: \.ssid) { net in
                            row { setup.pick(net) } label: {
                                Image(systemName: net.bars).foregroundStyle(Ink.accent).frame(width: 28)
                                Text(net.ssid)
                                Spacer()
                                if net.locked { Image(systemName: "lock.fill").font(.system(size: 13)).foregroundStyle(Ink.muted) }
                            }
                        }
                    }
                }
                Button("listen again") { setup.listen() }
                    .font(.system(size: 15)).foregroundStyle(Ink.muted).frame(maxWidth: .infinity, minHeight: 44)
            }
        case .password(let ssid):
            VStack(alignment: .leading, spacing: 16) {
                Text(ssid).font(.system(size: 22)).padding(.top, 12)
                SecureField("its password", text: $password)
                    .textContentType(.password).padding(14)
                    .background(Ink.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text("it goes to the k-chain over the secure link only; this phone keeps no copy.").font(.system(size: 13)).foregroundStyle(Ink.muted)
                Spacer()
                Button { setup.join(ssid, password: password); password = "" } label: { Text("join").frame(maxWidth: .infinity, minHeight: 54) }
                    .buttonStyle(GlassButton(primary: true)).disabled(password.isEmpty)
                Button("pick another") { password = ""; setup.step = .networks() }
                    .font(.system(size: 15)).foregroundStyle(Ink.muted).frame(maxWidth: .infinity, minHeight: 44)
            }
        case .done(let name):
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "checkmark.circle").font(.system(size: 56, weight: .light)).foregroundStyle(Ink.accent)
                Text("\(name) is on your wi-fi").font(.system(size: 24)).multilineTextAlignment(.center)
                Text("now pair it with your computer: on the k-chain open settings, k-hole, pair, and type the pin your computer shows in settings, remote, k-chain.")
                    .font(.system(size: 15)).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                Spacer()
                Button { dismiss() } label: { Text("done").frame(maxWidth: .infinity, minHeight: 54) }.buttonStyle(GlassButton(primary: true))
            }
        case .failed(let words):
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "exclamationmark.triangle").font(.system(size: 48, weight: .light)).foregroundStyle(Ink.warn)
                Text(words).font(.system(size: 17)).multilineTextAlignment(.center)
                Spacer()
                Button { setup.search() } label: { Text("try again").frame(maxWidth: .infinity, minHeight: 54) }.buttonStyle(GlassButton())
            }
        }
    }

    /// One line of a list, with the hairline under it.
    private func row(action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        VStack(spacing: 0) {
            Button(action: action) { HStack(content: label).font(.system(size: 17)).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading) }
            Divider().overlay(.white.opacity(0.1))
        }
    }

    /// What went wrong with the last try, over the screen that offers the next one.
    @ViewBuilder private func note(_ problem: String?) -> some View {
        if let problem { Text(problem).font(.system(size: 14)).foregroundStyle(Ink.warn) }
    }
}

struct Network: Equatable {
    let ssid: String
    let rssi: Int
    let locked: Bool
    /// Whether it will do: below -72 dBm a board loses it now and then.
    var bars: String { rssi > -72 ? "wifi" : "wifi.exclamationmark" }

    /// Each network once, the strongest first; a hidden one has no name to pick.
    static func shown(_ heard: [Network]) -> [Network] {
        var seen = Set<String>()
        return heard.sorted { $0.rssi > $1.rssi }.filter { !$0.ssid.isEmpty && seen.insert($0.ssid).inserted }
    }
}

@MainActor
final class KChainSetup: NSObject, ObservableObject, ESPDeviceConnectionDelegate {
    enum Step: Equatable {
        case intro, working(String), boards([String]), code(String, problem: String? = nil), networks(problem: String? = nil),
             password(String), done(String), failed(String)
    }
    @Published var step: Step = .intro
    private(set) var networks: [Network] = []
    private var device: ESPDevice?
    private var code = ""
    /// The step being waited for: an answer to an earlier one (ESPProvision may call back twice, or late) is nobody's.
    private var waiting = 0

    /// The board forgets the network that didn't work and listens for another: a WiFiCtrlPayload with TypeCmdCtrlReset
    /// on ESP-IDF's prov-ctrl endpoint.
    static let reset = Data([0x08, 0x01, 0x5A, 0x00])

    /// Waits for one answer, and says `late` when none comes.
    private func wait(_ words: String, seconds: Double, late: String) -> Int {
        waiting += 1
        let mine = waiting
        step = .working(words)
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if mine == waiting, case .working = step { fail(late) }
        }
        return mine
    }

    private func fail(_ words: String) { stop(); step = .failed(words) }

    private var dropped: String { String(localized: "the link to the k-chain dropped. try again close to it.") }
    private var nobody: String { String(localized: "no k-chain nearby. check that bluetooth is on, and that the k-chain is close and on its setup screen.") }

    func search() {
        stop()
        guard CBManager.authorization != .denied else {
            return fail(String(localized: "k-hole may not use bluetooth. allow it in the phone's settings, then try again."))
        }
        let mine = wait(String(localized: "looking for a k-chain…"), seconds: 30, late: nobody)
        ESPProvisionManager.shared.searchESPDevices(devicePrefix: "k-chain-", transport: .ble, security: .secure) { [weak self] found, _ in
            Task { @MainActor in
                guard let self, mine == self.waiting else { return }
                self.found((found ?? []).map(\.name))
            }
        }
    }

    func found(_ names: [String]) {
        waiting += 1
        let names = Set(names).sorted()
        switch names.count {
        case 0: fail(nobody)
        case 1: step = .code(names[0])
        default: step = .boards(names)
        }
    }

    /// Opens the secure link with the code on the board's screen. Every try takes a device of its own: ESPProvision
    /// keeps a failed session on the one it was tried with.
    func open(_ name: String, code: String) {
        stop()
        self.code = code
        let mine = wait(String(localized: "opening a secure link…"), seconds: 40, late: dropped)
        ESPProvisionManager.shared.createESPDevice(deviceName: name, transport: .ble, security: .secure, proofOfPossession: code) { [weak self] device, _ in
            Task { @MainActor in
                guard let self, mine == self.waiting else { return }
                guard let device else { return self.fail(self.nobody) }
                self.device = device
                device.connect(delegate: self) { status in
                    Task { @MainActor in self.linked(status, device: device, name: name, attempt: mine) }
                }
            }
        }
    }

    /// ESPProvision keeps this handler and calls it again whenever the Bluetooth link ends.
    private func linked(_ status: ESPSessionStatus, device: ESPDevice, name: String, attempt: Int) {
        guard self.device === device else { return }          // given up, or done: the link ending is expected
        switch status {
        case .connected: if attempt == waiting { listen() }
        case .failedToConnect(.bleFailedToConnect): fail(dropped)
        case .failedToConnect:
            stop()
            step = .code(name, problem: String(localized: "the k-chain didn't take that code. check its screen: after a few wrong ones it shows a new one."))
        default: fail(dropped)
        }
    }

    func listen() {
        guard let device else { return fail(dropped) }
        let mine = wait(String(localized: "listening for wi-fi…"), seconds: 40, late: dropped)
        device.scanWifiList { [weak self] list, _ in
            Task { @MainActor in
                guard let self, mine == self.waiting else { return }
                self.waiting += 1
                self.networks = Network.shown((list ?? []).map { Network(ssid: $0.ssid, rssi: Int($0.rssi), locked: $0.auth != .open) })
                self.step = .networks(problem: self.networks.isEmpty ? String(localized: "the k-chain hears no wi-fi. bring it closer to your router.") : nil)
            }
        }
    }

    func pick(_ network: Network) {
        if network.locked { step = .password(network.ssid) } else { join(network.ssid, password: "") }
    }

    func join(_ ssid: String, password: String) {
        guard let device else { return fail(dropped) }
        let mine = wait(String(localized: "joining \(ssid)…"), seconds: 90, late: dropped)
        device.provision(ssid: ssid, passPhrase: password) { [weak self] status in
            Task { @MainActor in
                guard let self, mine == self.waiting else { return }
                switch status {
                case .configApplied: break
                case .success:
                    self.stop()
                    self.step = .done(device.name)
                case .failure(let error): self.refused(ssid, by: error, device: device)
                }
            }
        }
    }

    /// The network didn't work: the board has to forget it before it takes another.
    private func refused(_ ssid: String, by error: ESPProvisionError, device: ESPDevice) {
        let mine = wait(String(localized: "listening for wi-fi…"), seconds: 20, late: dropped)
        device.sendData(path: "prov-ctrl", data: Self.reset) { [weak self] _, failure in
            Task { @MainActor in
                guard let self, mine == self.waiting else { return }
                guard failure == nil else { return self.fail(self.dropped) }
                self.waiting += 1
                self.step = .networks(problem: Self.why(error, ssid))
            }
        }
    }

    static func why(_ error: ESPProvisionError, _ ssid: String) -> String {
        switch error {
        case .wifiStatusAuthenticationError: return String(localized: "\(ssid) didn't take that password. pick it again and type the password once more.")
        case .wifiStatusNetworkNotFound: return String(localized: "the k-chain can't find \(ssid) any more. bring it closer to your router, or pick another.")
        default: return String(localized: "it couldn't join \(ssid). try again, or pick another.")
        }
    }

    func stop() {
        waiting += 1
        code = ""
        let ended = device
        device = nil
        ended?.disconnect()
    }

    // ESPDeviceConnectionDelegate: the code from the board's screen; Security 1 has no user
    nonisolated func getProofOfPossesion(forDevice: ESPDevice, completionHandler: @escaping (String) -> Void) {
        Task { @MainActor in completionHandler(self.code) }
    }
    nonisolated func getUsername(forDevice: ESPDevice, completionHandler: @escaping (String?) -> Void) { completionHandler(nil) }
}
