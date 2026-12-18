import Foundation

// Protocolo do bootloader HOTA (D6 / D6 Pro), obtido por engenharia reversa do
// HTLoader V2.0.6. Este arquivo só usa Foundation: CRC, montagem de pacotes,
// leitura do .prg e da resposta de informações do carregador.

enum Hota {
    static let vendorID = 0x0483
    static let productID = 0x5750
    static let reportLength = 64
    static let appBase: UInt32 = 0x0800_8000
    static let headerLength = 0x5C
    static let headerMagic: UInt32 = 0x1234_5678
    static let chunkSize = 0xE0

    static let cmdInfo: UInt8 = 0x20
    static let cmdReboot: UInt8 = 0x21
    static let cmdErase: UInt8 = 0x30
    static let cmdWrite: UInt8 = 0x32
    static let cmdVerify: UInt8 = 0x33

    static let siteBase = "https://www.hota-exp.com"
    static let supportPage = "https://www.hota-exp.com/index.php/service_l_2.html"

    /// Os quatro modelos da família D6 têm firmwares diferentes, mas o carregador e o
    /// cabeçalho do .prg só dizem "D6 Series". Quem escolhe o modelo é o usuário.
    struct Model: Hashable {
        let name: String
        /// Texto do link na página de suporte da HOTA.
        let siteLabel: String
        /// Link conhecido em nov/2026, usado se a página não puder ser lida.
        let fallbackPath: String
    }

    static let models: [Model] = [
        Model(name: "D6", siteLabel: "D6固件", fallbackPath: "/index.php/Service/down/id/696.html"),
        Model(name: "D6 Pro", siteLabel: "D6 Pro固件", fallbackPath: "/index.php/Service/down/id/870.html"),
        Model(name: "D6+", siteLabel: "D6+固件", fallbackPath: "/index.php/Service/down/id/763.html"),
        Model(name: "D6 Ultra", siteLabel: "D6Ultra固件", fallbackPath: "/index.php/Service/down/id/845.html"),
    ]
}

// MARK: - Bytes

func readU16(_ b: [UInt8], _ o: Int) -> Int {
    Int(b[o]) | (Int(b[o + 1]) << 8)
}

func readU32(_ b: [UInt8], _ o: Int) -> UInt32 {
    UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
}

func le32(_ v: UInt32) -> [UInt8] {
    [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
}

func cString(_ b: [UInt8], _ range: Range<Int>) -> String {
    let field = b[range]
    let end = field.firstIndex(of: 0) ?? field.endIndex
    return String(decoding: field[field.startIndex..<end], as: UTF8.self)
}

func versionText(_ v: [Int]) -> String {
    v.map(String.init).joined(separator: ".")
}

// MARK: - CRC

/// CRC-32/MPEG-2 alimentado em palavras de 32 bits little-endian
/// (o CRC de hardware do STM32, como o HTLoader calcula).
func crc32STM32(_ data: [UInt8]) -> UInt32 {
    let poly: UInt32 = 0x04C1_1DB7
    var crc: UInt32 = 0xFFFF_FFFF
    var i = 0
    while i < data.count {
        let take = min(4, data.count - i)
        var word: UInt32 = 0
        for k in 0..<take {
            word |= UInt32(data[i + k]) << UInt32(8 * k)
        }
        i += take
        var bit: UInt32 = 0x8000_0000
        while bit != 0 {
            let top = crc & 0x8000_0000
            crc = crc << 1
            if top != 0 { crc ^= poly }
            if word & bit != 0 { crc ^= poly }
            bit >>= 1
        }
    }
    return crc
}

// MARK: - Pacotes

/// 55 55 55 | 11 20 LEN DADOS… | SOMA_LO SOMA_HI
/// Depois de dois 0x55 seguidos entra um 0x11 de preenchimento.
func encodeFrame(_ data: [UInt8]) -> [UInt8] {
    precondition(data.count <= 255)
    let body: [UInt8] = [0x11, 0x20, UInt8(data.count)] + data
    let sum = body.reduce(0) { $0 + Int($1) } & 0xFFFF
    var out: [UInt8] = [0x55, 0x55, 0x55]
    var run = 0
    for b in body + [UInt8(sum & 0xFF)] {
        out.append(b)
        if b == 0x55 {
            run += 1
            if run > 1 {
                out.append(0x11)
                run = 0
            }
        } else {
            run = 0
        }
    }
    out.append(UInt8(sum >> 8)) // o HTLoader não aplica preenchimento neste byte
    return out
}

/// Mesma máquina de estados do HTLoader para as respostas do carregador.
struct FrameDecoder {
    private var state = 0
    private var preamble = 0
    private var run = 0
    private var sum = 0
    private var length = 0
    private var buffer: [UInt8] = []

    mutating func reset() {
        state = 0
        preamble = 0
        run = 0
    }

    /// Devolve o conteúdo de um pacote quando ele se completa.
    mutating func feed(_ byte: UInt8) -> [UInt8]? {
        if state == 0 {
            run = 0
            if byte == 0x55 {
                preamble += 1
                if preamble >= 3 {
                    preamble = 0
                    state = 1
                }
            } else {
                preamble = 0
            }
            return nil
        }
        if run > 1 { // byte de preenchimento
            run = 0
            return nil
        }
        run = (byte == 0x55) ? run + 1 : 0

        switch state {
        case 1:
            sum = Int(byte)
            state = 2
        case 2:
            if byte != 0x11 {
                state = 0
            } else {
                sum += Int(byte)
                state = 3
            }
        case 3:
            length = Int(byte)
            buffer = []
            sum += Int(byte)
            state = 4
        case 4:
            buffer.append(byte)
            sum += Int(byte)
            if buffer.count >= length { state = 6 }
        case 6:
            state = (Int(byte) == (sum & 0xFF)) ? 5 : 0
        case 5:
            state = 0
            if Int(byte) == ((sum >> 8) & 0xFF) { return buffer }
        default:
            state = 0
        }
        return nil
    }
}

// MARK: - Arquivo .prg

struct Firmware {
    let raw: [UInt8]
    let image: [UInt8]
    let address: UInt32
    let size: UInt32
    let imageCRC: UInt32
    let magic: UInt32
    let headerCRC: UInt32
    let company: String
    let model: String
    /// Versão do software dentro do arquivo, ex.: [1, 0, 53]
    let version: [Int]

    init?(_ raw: [UInt8]) {
        guard raw.count > Hota.headerLength else { return nil }
        self.raw = raw
        image = Array(raw[Hota.headerLength...])
        address = readU32(raw, 4)
        size = readU32(raw, 8)
        imageCRC = readU32(raw, 12)
        magic = readU32(raw, 16)
        headerCRC = readU32(raw, 0x58)
        company = cString(raw, 0x14..<0x3C)
        model = cString(raw, 0x3C..<0x50)
        version = [Int(raw[0x52]), Int(raw[0x53]), readU16(raw, 0x56)]
    }

    /// Lista de problemas; vazia quando o arquivo está íntegro.
    func validate() -> [String] {
        var errors: [String] = []
        if crc32STM32(Array(raw[0..<0x58])) != headerCRC {
            errors.append("CRC do cabeçalho não confere")
        }
        if magic != Hota.headerMagic {
            errors.append("Assinatura do arquivo inesperada")
        }
        if address != Hota.appBase {
            errors.append("Endereço de gravação inesperado")
        }
        if Int(size) != image.count {
            errors.append("Tamanho declarado diferente do tamanho real")
        }
        if crc32STM32(image) != imageCRC {
            errors.append("CRC da imagem não confere (arquivo corrompido)")
        }
        return errors
    }
}

// MARK: - Resposta do comando 0x20

struct DeviceInfo {
    let raw: [UInt8]
    let company: String
    let model: String
    let hardware: [Int]
    /// true = respondeu o bootloader (pode gravar); false = respondeu o firmware em uso.
    let isBootloader: Bool
    /// Versão do firmware instalado.
    let installed: [Int]
    /// Versão do bootloader.
    let bootloader: [Int]

    init?(_ r: [UInt8]) {
        guard r.count >= 0x5C, r[0] == Hota.cmdInfo else { return nil }
        raw = r
        company = cString(r, 0x18..<0x40)
        model = cString(r, 0x40..<0x54)
        hardware = [Int(r[0x54]), Int(r[0x55]), readU16(r, 0x58)]
        // Quem responde põe a própria versão em 0x56… e a do "outro programa" em 4…6.
        // Observado num D6 Pro: bootloader -> própria 1.0.4, outro 1.0.52;
        // firmware em uso -> própria 1.0.53, outro 0.0.4.
        let other = [Int(r[6]), Int(r[5]), Int(r[4])]
        let own = [Int(r[0x56]), Int(r[0x57]), readU16(r, 0x5A)]
        // Regra provisória: todo firmware HOTA é 1.x, e o bootloader aparece como 0.0.x
        // quando visto pelo firmware. Memória vazia (0.0.0 ou 255.255.255) só o bootloader vê.
        let blank = other == [0, 0, 0] || other == [255, 255, 255]
        isBootloader = other[0] != 0 || blank
        installed = isBootloader ? other : own
        bootloader = isBootloader ? own : other
    }

    /// As mesmas três checagens que o HTLoader faz antes de gravar.
    func problems(with fw: Firmware) -> [String] {
        var out: [String] = []
        if Array(raw[0x18..<0x40]) != Array(fw.raw[0x14..<0x3C]) {
            out.append("Fabricante do arquivo diferente do carregador")
        }
        if raw[0x55] != fw.raw[0x51] || raw[0x57] != fw.raw[0x53] {
            out.append("Versão de hardware incompatível com este arquivo")
        }
        let accepted: Bool
        if fw.model == "D6 Series" {
            accepted = ["D6", "D6 Pro", "D6 Series"].contains(model)
        } else {
            accepted = (fw.model == model)
        }
        if !accepted {
            out.append("Arquivo feito para \(fw.model), carregador é \(model)")
        }
        return out
    }
}
