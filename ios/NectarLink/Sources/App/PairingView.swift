// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UIKit

/// Pareamento pelo link do código QR do PC (`nectarlink://pair?...`).
///
/// Sem mDNS no iPhone (entitlement de multicast da Apple, que a conta grátis
/// não tem), não há lista de computadores "por perto". Dois caminhos:
/// - ler o QR do PC com a câmera do iPhone: o iOS abre este app com o link;
/// - colar aqui o link do QR.
/// Se o computador pedir comparação de código (6 dígitos), ela aparece aqui.
struct PairingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var pendingLink: String?
    @State private var link = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("nectarlink://pair?…", text: $link, axis: .vertical)
                        .lineLimit(2...5)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                    Button("Colar") {
                        if let text = UIPasteboard.general.string { link = text }
                    }
                    Button("Parear") { model.join(link: link) }
                        .disabled(link.isEmpty || model.pairing == .joining)
                } header: {
                    Text("Link do código QR")
                } footer: {
                    Text("No computador, abra o NectarLink e escolha parear um celular. Aponte a câmera do iPhone para o código QR, ou copie o link dele e cole aqui.")
                }

                stageSection
            }
            .navigationTitle("Parear computador")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isPaired ? "Concluir" : "Cancelar") { dismiss() }
                }
            }
            .onAppear(perform: takePending)
            .onChange(of: pendingLink) { _, _ in takePending() }
            // Aberto pelo QR com o app fechado: espera o core terminar de iniciar.
            .onChange(of: model.status) { _, _ in takePending() }
        }
    }

    private var isPaired: Bool {
        if case .paired = model.pairing { return true }
        return false
    }

    @ViewBuilder
    private var stageSection: some View {
        switch model.pairing {
        case .idle:
            EmptyView()
        case .joining:
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Conectando ao computador…")
                }
            }
        case .comparing(_, let code):
            Section {
                Text(code)
                    .font(.system(size: 40, weight: .semibold, design: .monospaced))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Código \(code.map(String.init).joined(separator: " "))")
                Button("Os códigos são iguais") { model.confirmCode(true) }
                Button("São diferentes", role: .destructive) { model.confirmCode(false) }
            } header: {
                Text("Confira o código")
            } footer: {
                Text("O mesmo código tem que aparecer no computador.")
            }
        case .confirmed:
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Esperando o computador confirmar…")
                }
            }
        case .paired(let name):
            Section {
                Label("Pareado com \(name).", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        case .failed(let reason):
            Section {
                Label(reason, systemImage: "xmark.circle")
                    .foregroundStyle(.red)
            }
        }
    }

    private func takePending() {
        guard let pending = pendingLink else { return }
        link = pending
        if case .failed(let reason) = model.status {
            pendingLink = nil
            model.pairing = .failed("O NectarLink não iniciou: \(reason)")
            return
        }
        guard model.status == .running else { return }
        pendingLink = nil
        model.join(link: pending)
    }
}
