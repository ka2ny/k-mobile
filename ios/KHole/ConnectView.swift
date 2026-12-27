import SwiftUI

/// Pairing with a computer, by scanning the code Settings > Remote > Pair a phone shows: the first screen, and the one
/// over the shell when you pair another computer (the first one stays until the new one answers). In the phone app's look: the k-hole mark on black, one sentence, one button; lowercase like every k-hole screen.
struct ConnectView: View {
    @EnvironmentObject var model: AppModel
    @State private var scanning = false
    @State private var typing = false
    @State private var address = ""
    @State private var problem = ""
    @State private var checking = false

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image("Mark").resizable().scaledToFit().frame(width: 92, height: 92).accessibilityHidden(true)
            Text("k-hole").font(.system(size: 34, weight: .regular)).kerning(-0.8)
            Text("on your computer, open settings, remote, and pair a phone. then scan the code it shows.")
                .font(.system(size: 16)).foregroundStyle(Ink.muted).multilineTextAlignment(.center).padding(.horizontal, 32)
            Spacer()
            if !problem.isEmpty {
                Text(problem).font(.system(size: 14)).foregroundStyle(Ink.warn).multilineTextAlignment(.center).padding(.horizontal, 24)
            }
            Button { scanning = true } label: {
                Label(checking ? "looking for it…" : "scan the code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(GlassButton(primary: true)).disabled(checking)
            Button("type its address instead") { typing = true }
                .font(.system(size: 15)).foregroundStyle(Ink.muted).frame(minHeight: 44).disabled(checking)
            if model.computer != nil {
                Button("back to \(model.host)") { model.pairing = false }
                    .font(.system(size: 15)).foregroundStyle(Ink.muted).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 12)
        .foregroundStyle(Ink.text)
        .sheet(isPresented: $scanning) {
            QRScannerView { text in
                scanning = false
                if let link = PairingLink(scanned: text) { connect(link) }
                else { problem = String(localized: "that isn't a k-hole pairing code. pair a phone on the computer and scan the code it shows.") }
            }
            .ignoresSafeArea()
        }
        .alert("the computer's address", isPresented: $typing) {
            TextField("https://computer.tailnet.ts.net:8443", text: $address)
                .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
            Button("connect") {
                if let link = PairingLink(typed: address) { connect(link) }
                else { problem = String(localized: "the address starts with https:// and names your computer.") }
            }
            Button("cancel", role: .cancel) {}
        } message: {
            Text("then pair with the pin it shows, as in the phone app.")
        }
    }

    private func connect(_ link: PairingLink) {
        problem = ""
        checking = true
        Task {
            problem = await model.connect(link)?.words(link.home.host ?? "") ?? ""
            checking = false
        }
    }
}

/// The phone app's glass button: a raised plane, the accent for the main one.
struct GlassButton: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(primary ? Ink.onAccent : Ink.text)
            .background(primary ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Ink.glass), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(primary ? 0 : 0.12)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
