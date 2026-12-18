import AppKit
import Foundation

@MainActor
final class Updater: ObservableObject {
    enum Phase: Equatable {
        case waiting      // nada plugado
        case probing      // plugado, perguntando a versão
        case noResponse   // plugado, mas o bootloader não respondeu
        case ready        // versão lida
        case flashing     // gravando
    }

    @Published var phase: Phase = .waiting
    @Published var device: DeviceInfo?
    @Published var firmware: Firmware?
    @Published var selectedModel: Hota.Model?
    @Published var firmwareFromSite = false
    @Published var firmwareOrigin = ""
    @Published var downloading = false
    @Published var step = ""
    @Published var progress = 0.0
    @Published var resultMessage: String?
    @Published var resultIsError = false
    @Published var log: [String] = []

    private let hid = HIDTransport()
    private var decoder = FrameDecoder()
    private var inbox: [[UInt8]] = []
    private var started = false
    private var probing = false

    // MARK: Início

    func start() {
        guard !started else { return }
        started = true
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)

        hid.onConnect = { [weak self] in self?.deviceAttached() }
        hid.onDisconnect = { [weak self] in self?.deviceDetached() }
        hid.onBytes = { [weak self] bytes in self?.receive(bytes) }
        hid.start()

        if let saved = UserDefaults.standard.string(forKey: "model"),
           let model = Hota.models.first(where: { $0.name == saved }) {
            select(model)
        }
    }

    func select(_ model: Hota.Model) {
        selectedModel = model
        UserDefaults.standard.set(model.name, forKey: "model")
        if firmwareFromSite { firmware = nil }
        Task { await downloadLatest() }
    }

    private func addLog(_ text: String) {
        log.append(text)
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    // MARK: USB

    private func deviceAttached() {
        guard phase != .flashing else { return }
        addLog("USB conectado.")
        Task { await probe() }
    }

    private func deviceDetached() {
        addLog("USB desconectado.")
        device = nil
        if phase != .flashing { phase = .waiting }
    }

    private func receive(_ bytes: [UInt8]) {
        for b in bytes {
            if let frame = decoder.feed(b) { inbox.append(frame) }
        }
    }

    private func send(_ data: [UInt8]) -> Bool {
        inbox.removeAll()
        decoder.reset()
        let frame = encodeFrame(data)
        var offset = 0
        while offset < frame.count {
            var report = Array(frame[offset..<min(offset + Hota.reportLength, frame.count)])
            report += [UInt8](repeating: 0, count: Hota.reportLength - report.count)
            if !hid.write(report) { return false }
            offset += Hota.reportLength
        }
        return true
    }

    private func waitFrame(_ command: UInt8, timeoutMs: Int) async -> [UInt8]? {
        let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000)
        while Date() < deadline {
            if let frame = inbox.first(where: { $0.first == command }) {
                inbox.removeAll()
                return frame
            }
            if !hid.isConnected { return nil }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        return nil
    }

    private func transact(_ data: [UInt8], timeoutMs: Int) async -> [UInt8]? {
        guard send(data) else { return nil }
        return await waitFrame(data[0], timeoutMs: timeoutMs)
    }

    // MARK: Leitura da versão

    func probe() async {
        guard !probing, phase != .flashing, hid.isConnected else { return }
        probing = true
        defer { probing = false }
        phase = .probing
        for _ in 0..<3 {
            if let reply = await transact([Hota.cmdInfo], timeoutMs: 1000),
               let info = DeviceInfo(reply) {
                device = info
                phase = .ready
                addLog("\(info.model) em modo \(info.isBootloader ? "de atualização" : "normal"): hardware \(versionText(info.hardware)), firmware \(versionText(info.installed)), bootloader \(versionText(info.bootloader))")
                addLog("Resposta bruta: " + reply.map { String(format: "%02x", $0) }.joined(separator: " "))
                return
            }
            if !hid.isConnected {
                phase = .waiting
                return
            }
        }
        addLog("O carregador não respondeu ao pedido de versão.")
        phase = .noResponse
    }

    /// Sai do bootloader sem gravar nada.
    func reboot() async {
        guard phase == .ready, device?.isBootloader == true else { return }
        _ = await transact([Hota.cmdReboot], timeoutMs: 500)
        addLog("Pedido de reinício enviado.")
    }

    // MARK: Firmware

    func downloadLatest() async {
        guard !downloading, let model = selectedModel else { return }
        downloading = true
        defer { downloading = false }
        do {
            var request = URLRequest(url: await firmwareURL(for: model))
            request.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 60
            let (data, _) = try await URLSession.shared.data(for: request)

            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("hota-" + UUID().uuidString)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let zip = dir.appendingPathComponent("firmware.zip")
            try data.write(to: zip)

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zip.path, dir.path]
            try unzip.run()
            unzip.waitUntilExit()

            let files = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            guard let prg = files.first(where: { $0.pathExtension.lowercased() == "prg" }) else {
                addLog("O download da HOTA não trouxe um arquivo .prg.")
                return
            }
            guard selectedModel == model else { return }
            loadFirmware(at: prg, fromSite: true)
        } catch {
            addLog("Não consegui baixar do site da HOTA: \(error.localizedDescription)")
        }
    }

    /// Procura na página de suporte o link atual do firmware do modelo.
    private func firmwareURL(for model: Hota.Model) async -> URL {
        let fallback = URL(string: Hota.siteBase + model.fallbackPath)!
        var request = URLRequest(url: URL(string: Hota.supportPage)!)
        request.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        guard let result = try? await URLSession.shared.data(for: request) else { return fallback }
        let html = String(decoding: result.0, as: UTF8.self)
        let pattern = "href=\"([^\"]+)\">下载</a>\\s*"
            + NSRegularExpression.escapedPattern(for: model.siteLabel) + "\\s*</li>"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html),
              let url = URL(string: Hota.siteBase + String(html[range])) else {
            addLog("Não achei o link de \(model.name) na página da HOTA; usando o link conhecido.")
            return fallback
        }
        return url
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Escolha o arquivo de firmware (.prg)"
        if panel.runModal() == .OK, let url = panel.url {
            loadFirmware(at: url, fromSite: false)
        }
    }

    private func loadFirmware(at url: URL, fromSite: Bool) {
        guard let data = try? Data(contentsOf: url), let fw = Firmware([UInt8](data)) else {
            addLog("\(url.lastPathComponent) não é um arquivo .prg válido.")
            return
        }
        let errors = fw.validate()
        if !errors.isEmpty {
            addLog("\(url.lastPathComponent) recusado: " + errors.joined(separator: "; "))
            return
        }
        firmware = fw
        firmwareFromSite = fromSite
        firmwareOrigin = fromSite ? "site da HOTA (\(selectedModel?.name ?? "?"))" : url.lastPathComponent
        addLog("Firmware \(versionText(fw.version)) carregado de \(firmwareOrigin), CRC conferido.")
    }

    // MARK: Decisão

    /// Motivos que impedem a gravação; vazio quando pode gravar.
    var blockers: [String] {
        guard let dev = device, let fw = firmware else { return [] }
        return dev.problems(with: fw)
    }

    var isOlder: Bool {
        guard let dev = device, let fw = firmware else { return false }
        return fw.version.lexicographicallyPrecedes(dev.installed)
    }

    var canFlash: Bool {
        phase == .ready && device?.isBootloader == true && firmware != nil && blockers.isEmpty
    }

    var isNewer: Bool {
        guard let dev = device, let fw = firmware else { return false }
        return dev.installed.lexicographicallyPrecedes(fw.version)
    }

    // MARK: Gravação

    func flash() async {
        guard canFlash, let fw = firmware else { return }
        phase = .flashing
        progress = 0
        resultMessage = nil
        let failure = await runFlash(fw)
        if let failure = failure {
            resultIsError = true
            resultMessage = failure + " O bootloader fica numa área separada: entre nele de novo (CH + energia + USB) e repita."
            addLog("Falhou: " + failure)
        } else {
            resultIsError = false
            resultMessage = "Firmware \(versionText(fw.version)) gravado e verificado pelo carregador."
            addLog("Concluído.")
        }
        step = ""
        device = nil
        phase = hid.isConnected ? .noResponse : .waiting
        if hid.isConnected {
            // Dá tempo de o carregador reiniciar antes de perguntar a versão de novo.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await probe()
        }
    }

    private func runFlash(_ fw: Firmware) async -> String? {
        let range = le32(fw.address) + le32(fw.size)

        step = "Apagando a memória…"
        addLog(step)
        guard send([Hota.cmdErase, 0, 0, 0] + range) else { return "Não consegui enviar o comando de apagar." }
        guard await waitFrame(Hota.cmdErase, timeoutMs: 15_000) != nil else {
            return "O carregador não confirmou o apagamento."
        }

        step = "Gravando…"
        addLog(step)
        var offset = 0
        var timeout = 10_000
        while offset < fw.image.count {
            let end = min(offset + Hota.chunkSize, fw.image.count)
            var chunk = Array(fw.image[offset..<end])
            let count = chunk.count
            chunk += [UInt8](repeating: 0, count: Hota.chunkSize - count)
            let packet = [Hota.cmdWrite, 0, 0, 0] + le32(fw.address + UInt32(offset)) + le32(UInt32(count)) + chunk
            guard await transact(packet, timeoutMs: timeout) != nil else {
                return "A gravação parou em \(offset) de \(fw.image.count) bytes."
            }
            offset = end
            timeout = 5_000
            progress = Double(offset) / Double(fw.image.count)
        }

        step = "Verificando…"
        addLog(step)
        guard await transact([Hota.cmdVerify, 0, 0, 0] + range, timeoutMs: 3_000) != nil else {
            return "O carregador não confirmou a verificação dos dados."
        }

        step = "Reiniciando o carregador…"
        addLog(step)
        for _ in 0..<3 {
            if await transact([Hota.cmdReboot], timeoutMs: 500) != nil { break }
            if !hid.isConnected { break }
        }
        return nil
    }
}
