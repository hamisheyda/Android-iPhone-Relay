import Foundation

/// Envelope for every message exchanged over the Relay Bridge WebSocket.
/// All message-specific data lives inside `payload` as arbitrary JSON;
/// `type` tells the peer how to interpret it.
public struct RelayMessage: Codable, Identifiable {
    public let id: String
    public let type: MessageType
    public let timestamp: Int64
    public let payload: [String: AnyCodable]

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case timestamp
        case payload
    }

    public init(
        type: MessageType,
        id: String = UUID().uuidString,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        payload: [String: AnyCodable] = [:]
    ) {
        self.id = id
        self.type = type
        self.timestamp = timestamp
        self.payload = payload
    }

    /// Tolerant decoding: `id`, `timestamp` and `payload` fall back to
    /// defaults when the peer omits them; only `type` is mandatory.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        type = try container.decode(MessageType.self, forKey: .type)
        timestamp = try container.decodeIfPresent(Int64.self, forKey: .timestamp)
            ?? Int64(Date().timeIntervalSince1970 * 1000)
        payload = try container.decodeIfPresent([String: AnyCodable].self, forKey: .payload) ?? [:]
    }

    /// Serializes the message to a compact JSON string.
    /// Returns nil on any encoding failure.
    public func encodeToJson() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = []
        guard let data = try? encoder.encode(self),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    /// Parses a raw JSON string into a RelayMessage.
    /// Returns nil on any decoding/serialization failure.
    public static func decodeFromJson(_ json: String) -> RelayMessage? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(RelayMessage.self, from: data)
    }
}

/// A type-erased Codable wrapper for arbitrary JSON values.
/// Handles null, bool, int, double, string, array and dictionary.
public enum AnyCodable: Codable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([AnyCodable])
    case dictionary([String: AnyCodable])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([AnyCodable].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: AnyCodable].self) {
            self = .dictionary(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let values):
            try container.encode(values)
        case .dictionary(let values):
            try container.encode(values)
        }
    }

    // MARK: - Convenience accessors

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var intValue: Int64? {
        switch self {
        case .int(let value): return value
        case .double(let value): return Int64(value)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let value): return value
        case .int(let value): return Double(value)
        default: return nil
        }
    }
}

// MARK: - ExpressibleBy literals

extension AnyCodable: ExpressibleByNilLiteral,
                      ExpressibleByBooleanLiteral,
                      ExpressibleByIntegerLiteral,
                      ExpressibleByFloatLiteral,
                      ExpressibleByStringLiteral,
                      ExpressibleByArrayLiteral,
                      ExpressibleByDictionaryLiteral {

    public init(nilLiteral: ()) {
        self = .null
    }

    public init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    public init(integerLiteral value: Int64) {
        self = .int(value)
    }

    public init(floatLiteral value: Double) {
        self = .double(value)
    }

    public init(stringLiteral value: String) {
        self = .string(value)
    }

    public init(arrayLiteral elements: AnyCodable...) {
        self = .array(elements)
    }

    public init(dictionaryLiteral elements: (String, AnyCodable)...) {
        self = .dictionary(Dictionary(uniqueKeysWithValues: elements))
    }
}