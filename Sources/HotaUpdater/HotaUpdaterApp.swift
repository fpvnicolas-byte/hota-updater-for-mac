import SwiftUI

@main
struct HotaUpdaterApp: App {
    @StateObject private var updater = Updater()

    var body: some Scene {
        WindowGroup("HOTA Updater") {
            ContentView()
                .environmentObject(updater)
                .onAppear { updater.start() }
        }
        .windowResizability(.contentSize)
    }
}

struct ContentView: View {
    @EnvironmentObject var up: Updater
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("HOTA Updater").font(.title2).bold()
                Text("Atualização de firmware do HOTA D6 / D6 Pro pelo Mac")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            GroupBox("Carregador") {
                deviceSection.frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }
            GroupBox("Firmware") {
                firmwareSection.frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }

            actionSection

            if let message = up.resultMessage {
                Label(message, systemImage: up.resultIsError ? "xmark.octagon.fill" : "checkmark.seal.fill")
                    .foregroundStyle(up.resultIsError ? Color.red : Color.green)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView {
                Text(up.log.joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 110)
        }
        .padding(20)
        .frame(width: 500)
        .alert("Gravar o firmware agora?", isPresented: $confirming) {
            Button("Gravar", role: .destructive) { Task { await up.flash() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Vou gravar o firmware de: \(up.firmwareOrigin). Confira se é o modelo exato do seu carregador: gravar o firmware de outro modelo pode deixá-lo inutilizável.\n\nLeva cerca de um minuto. Não desligue o carregador nem tire o cabo USB até terminar.")
        }
    }

    // MARK: Carregador

    @ViewBuilder
    private var deviceSection: some View {
        switch up.phase {
        case .waiting:
            VStack(alignment: .leading, spacing: 6) {
                Label("Aguardando o carregador…", systemImage: "cable.connector")
                Text("Ligue o carregador e conecte o cabo USB (porta micro USB) ao Mac.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .probing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Carregador detectado, lendo a versão…")
            }
        case .noResponse:
            VStack(alignment: .leading, spacing: 6) {
                Label("Conectado, mas o carregador não respondeu", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                bootloaderSteps
                Button("Tentar de novo") { Task { await up.probe() } }
            }
        case .ready, .flashing:
            if let dev = up.device {
                VStack(alignment: .leading, spacing: 4) {
                    Label("HOTA \(dev.model)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("Firmware instalado: \(versionText(dev.installed))").font(.headline)
                    Text("Hardware \(versionText(dev.hardware)) · Bootloader \(versionText(dev.bootloader)) · \(dev.isBootloader ? "modo de atualização" : "modo normal")")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("O carregador só informa a família, não o modelo exato.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var bootloaderSteps: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Para entrar no modo de atualização:")
            Text("1. Desligue o carregador da energia (deixe o USB conectado).")
            Text("2. Segure o botão CH e ligue a energia.")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    // MARK: Firmware

    @ViewBuilder
    private var firmwareSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Modelo do seu carregador", selection: Binding(
                get: { up.selectedModel },
                set: { if let model = $0 { up.select(model) } }
            )) {
                Text("Escolha…").tag(Hota.Model?.none)
                ForEach(Hota.models, id: \.self) { model in
                    Text(model.name).tag(Hota.Model?.some(model))
                }
            }
            .disabled(up.phase == .flashing)
            if let fw = up.firmware {
                Text("Versão disponível: \(versionText(fw.version))").font(.headline)
                Text("\(fw.model) · \(fw.image.count) bytes · origem: \(up.firmwareOrigin)")
                    .font(.caption).foregroundStyle(.secondary)
            } else if up.downloading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Baixando a versão mais recente do site da HOTA…")
                }
            } else {
                Text(up.selectedModel == nil ? "Escolha o modelo para baixar o firmware certo." : "Nenhum firmware carregado.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Baixar do site da HOTA") { Task { await up.downloadLatest() } }
                    .disabled(up.downloading || up.phase == .flashing || up.selectedModel == nil)
                Button("Escolher arquivo .prg…") { up.chooseFile() }
                    .disabled(up.phase == .flashing)
            }
        }
    }

    // MARK: Ação

    @ViewBuilder
    private var actionSection: some View {
        if up.phase == .flashing {
            VStack(alignment: .leading, spacing: 6) {
                Text(up.step)
                ProgressView(value: up.progress)
                Text("Não desligue o carregador nem tire o cabo USB.")
                    .font(.caption).foregroundStyle(.orange)
            }
        } else if let dev = up.device, let fw = up.firmware, up.phase == .ready, !dev.isBootloader {
            VStack(alignment: .leading, spacing: 6) {
                if up.isNewer {
                    Label("Há uma versão nova: \(versionText(dev.installed)) → \(versionText(fw.version))", systemImage: "arrow.up.circle.fill")
                        .font(.headline)
                    Text("Para atualizar, coloque o carregador no modo de atualização:")
                    Text("1. Desligue o carregador da energia (deixe o USB conectado).")
                    Text("2. Segure o botão CH e ligue a energia.")
                } else {
                    Label("O carregador já está na versão mais recente.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
        } else if let dev = up.device, let fw = up.firmware, up.phase == .ready {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(up.blockers, id: \.self) { reason in
                    Label(reason, systemImage: "nosign")
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if up.isOlder {
                    Label("Este arquivo (\(versionText(fw.version))) é mais antigo que o instalado (\(versionText(dev.installed))). Isso costuma indicar modelo errado.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if up.blockers.isEmpty && !up.isNewer {
                    Text("O carregador já está na versão \(versionText(dev.installed)).")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    if up.isNewer {
                        Button("Atualizar \(versionText(dev.installed)) → \(versionText(fw.version))") { confirming = true }
                            .buttonStyle(.borderedProminent)
                            .disabled(!up.canFlash)
                    } else {
                        Button("Gravar a versão \(versionText(fw.version))") { confirming = true }
                            .disabled(!up.canFlash)
                    }
                    Button("Sair sem gravar") { Task { await up.reboot() } }
                }
                .controlSize(.large)
            }
        }
    }
}
