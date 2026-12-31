import Foundation

/// A single SMS message relayed from the Android host over the
/// Relay Bridge WebSocket (wire type: SMS_RECEIVED).
public struct SMSMessage: Identifiable, Codable, Equatable {

    /// Row id assigned by the Room database on the Android host.
    public let id: Int

    /// Display name or phone number of the originating sender.
    public let sender: String

    /// Full message body (multi-part chunks already merged on the Android side).
    public let body: String

    /// Milliseconds since the Unix epoch.
    public let timestamp: Int64

    // MARK: - Computed properties

    /// The message time as a Foundation `Date` (milliseconds → seconds).
    public var date: Date {
        Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000.0)
    }

    /// Extracts a 4–6 digit verification/OTP code when present, so the UI
    /// can offer a one-tap copy action.
    ///
    /// Strategy:
    ///  1. Prefer a digit group referenced by common keywords
    ///     ("Your verification code is 452913").
    ///  2. Otherwise accept the first standalone 4–6 digit group that is
    ///     not an obvious year (e.g. 2026).
    public var detectedOtpCode: String? {
        if let referenced = firstKeywordReferencedCode() {
            return referenced
        }
        return firstStandaloneCode()
    }

    /// True when the body contains Arabic / Persian / Hebrew script.
    /// Used by the chat UI to align those messages to the trailing edge.
    public var isRightToLeftText: Bool {
        body.range(
            of: "[\u{0590}-\u{05FF}\u{0600}-\u{06FF}\u{0750}-\u{077F}\u{08A0}-\u{08FF}]",
            options: .regularExpression
        ) != nil
    }

    // MARK: - OTP extraction

    private func firstKeywordReferencedCode() -> String? {
        let pattern = #"(?i)(?:code|otp|pin|passcode|token|password|verification|verify)[^\d]{0,24}(\d{4,6})(?!\d)"#
        return allMatches(of: pattern).first
    }

    private func firstStandaloneCode() -> String? {
        let pattern = #"(?<!\d)(\d{4,6})(?!\d)"#
        for candidate in allMatches(of: pattern) {
            if candidate.count == 4,
               let value = Int(candidate),
               (1900...2099).contains(value) {
                continue // Skip year-like numbers such as 2026.
            }
            return candidate
        }
        return nil
    }

    private func allMatches(of pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsBody = body as NSString
        return regex
            .matches(in: body, range: NSRange(location: 0, length: nsBody.length))
            .compactMap { match -> String? in
                guard match.numberOfRanges > 1,
                      let range = Range(match.range(at: 1), in: body) else { return nil }
                return String(body[range])
            }
    }
}