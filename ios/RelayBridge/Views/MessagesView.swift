import SwiftUI
import UIKit

/// Messages tab: shows every SMS relayed from the Android host with
/// sender avatars, timestamps, RTL/Persian-aware text alignment and
/// one-tap OTP code copying.
struct MessagesView: View {

    @EnvironmentObject private var webSocketClient: WebSocketClient

    /// The OTP code most recently copied (drives inline button state).
    @State private var copiedCode: String?

    var body: some View {
        NavigationStack {
            Group {
                if webSocketClient.receivedMessages.isEmpty {
                    emptyState
                } else {
                    messageList
                }
            }
            .background(Color(UIColor.systemGroupedBackground))
            .navigationTitle("Messages")
            .toolbar {
                if !webSocketClient.receivedMessages.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(role: .destructive) {
                            webSocketClient.clearMessages()
                        } label: {
                            Image(systemName: "trash")
                                .symbolRenderingMode(.hierarchical)
                        }
                        .accessibilityLabel("Clear message history")
                    }
                }
            }
        }
    }

    // MARK: - Message list

    private var messageList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(webSocketClient.receivedMessages) { message in
                    MessageCard(
                        message: message,
                        copiedCode: copiedCode,
                        onCopyCode: copyCode
                    )
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .animation(.easeInOut(duration: 0.25), value: webSocketClient.receivedMessages)
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 54, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.quaternary)

            Text("No Messages Yet")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)

            Text("SMS messages relayed from your Android phone will appear here once you are paired and connected.")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Actions

    private func copyCode(_ code: String) {
        UIPasteboard.general.string = code

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        withAnimation(.easeInOut(duration: 0.2)) {
            copiedCode = code
        }

        // Revert the inline button after a short confirmation window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if copiedCode == code {
                    copiedCode = nil
                }
            }
        }
    }
}

// MARK: - Message card

private struct MessageCard: View {

    let message: SMSMessage
    let copiedCode: String?
    let onCopyCode: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                avatar

                VStack(alignment: .leading, spacing: 2) {
                    Text(message.sender)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(Self.formattedTimestamp(message.date))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 0)
            }

            // Body text: aligns to the trailing edge for RTL scripts
            // (Persian/Arabic/Hebrew) and to the leading edge otherwise.
            Text(message.body)
                .font(.body)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .multilineTextAlignment(message.isRightToLeftText ? .trailing : .leading)
                .frame(
                    maxWidth: .infinity,
                    alignment: message.isRightToLeftText ? .trailing : .leading
                )
                .fixedSize(horizontal: false, vertical: true)

            if let code = message.detectedOtpCode {
                OtpCopyButton(
                    code: code,
                    isCopied: copiedCode == code,
                    action: { onCopyCode(code) }
                )
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
        )
    }

    private var avatar: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [.blue, .indigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Image(systemName: "person.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 38, height: 38)
        .accessibilityHidden(true)
    }

    // MARK: - Timestamp formatting

    private static func formattedTimestamp(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return timeFormatter.string(from: date)
        }
        return dateTimeFormatter.string(from: date)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d · HH:mm"
        return formatter
    }()
}

// MARK: - OTP copy button

private struct OtpCopyButton: View {

    let code: String
    let isCopied: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.subheadline.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)

                Text(isCopied ? "Copied (\(code))" : "Copy Code (\(code))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(
                    isCopied ? Color.green.opacity(0.14) : Color.blue.opacity(0.12)
                )
            )
            .foregroundStyle(isCopied ? .green : .blue)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copy verification code \(code)")
        .accessibilityHint("Copies \(code) to the clipboard")
    }
}