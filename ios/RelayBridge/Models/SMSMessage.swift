import Foundation

struct SMSMessage: Identifiable, Codable, Equatable {
    let id: Int
    let sender: String
    let body: String
    let timestamp: Int64
    var isOutgoing: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case sender
        case body
        case timestamp
        case isOutgoing
    }

    init(
        id: Int,
        sender: String,
        body: String,
        timestamp: Int64,
        isOutgoing: Bool = false
    ) {
        self.id = id
        self.sender = sender
        self.body = body
        self.timestamp = timestamp
        self.isOutgoing = isOutgoing
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.sender = try container.decode(String.self, forKey: .sender)
        self.body = try container.decode(String.self, forKey: .body)
        self.timestamp = try container.decode(Int64.self, forKey: .timestamp)
        self.isOutgoing = try container.decodeIfPresent(Bool.self, forKey: .isOutgoing) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(sender, forKey: .sender)
        try container.encode(body, forKey: .body)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(isOutgoing, forKey: .isOutgoing)
    }

    var date: Date {
        Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000.0)
    }

    var detectedOtpCode: String? {
        let keywordPattern = #"(?i)(?:code|otp|pin|passcode|token|password|verification|verify|رمز|کد)[^\d]{0,24}(\d{4,6})(?!\d)"#
        if let regex = try? NSRegularExpression(pattern: keywordPattern, options: []) {
            let nsString = body as NSString
            let range = NSRange(location: 0, length: nsString.length)
            if let match = regex.firstMatch(in: body, options: [], range: range),
               match.numberOfRanges > 1 {
                let codeRange = match.range(at: 1)
                if codeRange.location != NSNotFound {
                    return nsString.substring(with: codeRange)
                }
            }
        }

        let standalonePattern = #"(?<!\d)(\d{4,6})(?!\d)"#
        if let regex = try? NSRegularExpression(pattern: standalonePattern, options: []) {
            let nsString = body as NSString
            let range = NSRange(location: 0, length: nsString.length)
            let matches = regex.matches(in: body, options: [], range: range)
            for match in matches {
                let candidate = nsString.substring(with: match.range)
                if let num = Int(candidate), num >= 1900 && num <= 2099 && candidate.count == 4 {
                    continue
                }
                return candidate
            }
        }

        return nil
    }

    var isRightToLeftText: Bool {
        for scalar in body.unicodeScalars {
            switch scalar.value {
            case 0x0590...0x05FF,
                 0x0600...0x06FF,
                 0x0750...0x077F,
                 0x08A0...0x08FF:
                return true
            default:
                break
            }
        }
        return false
    }
}