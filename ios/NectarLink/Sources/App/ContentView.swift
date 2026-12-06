// SPDX-License-Identifier: GPL-3.0-or-later
import NectarLinkCore
import SwiftUI

/// Tela inicial: estado do core e da rede, lista de PCs pareados.
struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var pairingOpen: Bool
    @Binding var pendingLink: String?

    var body: some View {
        NavigationStack {
            List {
                statusSection
                devicesSection
            }
            .navigationTitle("NectarLink")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        pairingOpen = true
                    } label: {
                        Label("Parear computador", systemImage: "plus")
                    }
                    .disabled(model.status != .running)
                }
            }
            .navigationDestination(for: String.self) { id in
                DeviceDetailView(id: id)
            }
        }
        .sheet(isPresented: $pairingOpen, onDismiss: { model.endPairing() }) {
            PairingView(pendingLink: $pendingLink)
                .environmentObject(model)
        }
        .alert(
            "Link do computador",
            isPresented: Binding(
                get: { model.incomingLink != nil },
                set: { if !$0 { model.incomingLink = nil } }
            ),
            presenting: model.incomingLink
        ) { _ in
            Button("Abrir") { model.openIncomingLink() }
            Button("Agora não", role: .cancel) { model.incomingLink = nil }
        } message: { link in
            Text("\(link.fromName) enviou:\n\(link.url)")
        }
        .alert(
            "NectarLink",
            isPresented: Binding(
                get: { model.message != nil },
                set: { if !$0 { model.message = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
        .task { model.start() }
    }

    @ViewBuilder
    private var statusSection: some View {
        Section {
            switch model.status {
            case .stopped, .starting:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Iniciando…")
                }
            case .running:
                Label(
                    model.hasLocalNetwork ? "Pronto · Wi-Fi" : "Pronto · sem Wi-Fi",
                    systemImage: model.hasLocalNetwork ? "wifi" : "wifi.slash"
                )
            case .failed(let reason):
                VStack(alignment: .leading, spacing: 8) {
                    Label("Não iniciou", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Tentar de novo") { model.start() }
                }
            }
            Toggle("Conectar fora de casa (relay)", isOn: $model.awayMode)
        } header: {
            Text("Este iPhone")
        } footer: {
            Text("Com isto ligado, o iPhone alcança o computador pela internet quando não estão na mesma rede. O iPhone não procura computadores sozinho na rede: o pareamento é pelo link do código QR.")
        }
    }

    @ViewBuilder
    private var devicesSection: some View {
        Section("Computadores pareados") {
            if model.devices.isEmpty {
                Text("Nenhum ainda. Toque em + para parear.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.sortedDevices, id: \.id) { device in
                    NavigationLink(value: device.id) {
                        DeviceRow(device: device)
                    }
                    .swipeActions {
                        Button("Desparear", role: .destructive) {
                            model.unpair(device.id)
                        }
                    }
                }
            }
        }
    }
}

struct DeviceRow: View {
    let device: PairedDevice

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: device.info.kind == .laptop ? "laptopcomputer" : "desktopcomputer")
                .foregroundStyle(AppModel.isOnline(device.link) ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.info.name)
                Text(AppModel.describe(device.link))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Um PC pareado: estado e as ações do MVP.
struct DeviceDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var link = ""
    @State private var confirmUnpair = false

    var body: some View {
        Form {
            if let device = model.devices[id] {
                Section("Estado") {
                    LabeledContent("Conexão", value: AppModel.describe(device.link))
                    LabeledContent("Sistema", value: "\(device.info.os) \(device.info.osVersion)")
                }
                Section("Área de transferência") {
                    Button("Enviar o texto copiado no iPhone") {
                        model.sendClipboard(to: id)
                    }
                    .disabled(!AppModel.isOnline(device.link))
                }
                Section("Abrir link no computador") {
                    TextField("https://…", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Abrir no computador") {
                        model.sendLink(link, to: id)
                    }
                    .disabled(link.isEmpty || !AppModel.isOnline(device.link))
                }
                Section {
                    Button("Desparear", role: .destructive) { confirmUnpair = true }
                }
            } else {
                Text("Este computador não está mais pareado.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(model.devices[id]?.info.name ?? "Computador")
        .confirmationDialog("Desparear este computador?", isPresented: $confirmUnpair, titleVisibility: .visible) {
            Button("Desparear", role: .destructive) {
                model.unpair(id)
                dismiss()
            }
        }
    }
}
