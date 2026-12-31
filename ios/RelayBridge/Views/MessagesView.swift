import SwiftUI

struct MessagesView: View {

    @EnvironmentObject private var client: WebSocketClient

    @State private var inputText: String = ""
    @State private var activeRecipient: String = ""
    @State private var isComposeSheetPresented: Bool = false
    @State private var conversationFilter: String? = nil
    @FocusState private var isInputFocused: Bool

    private var sortedMessages: [SMSMessage] {
        client.receivedMessages.sorted { $0.timestamp < $1.timestamp }
    }

    private var filteredMessages: [SMSMessage] {
        if let filter = conversationFilter {
            return sortedMessages.filter { $0.sender == filter }
        }
        return sortedMessages
    }

    private var distinctSenders: [String] {
        var seen = Set<String>()
        var list: [String] = []
        for msg in client.receivedMessages.reversed() {
            if !seen.contains(msg.sender) {
                seen.insert(msg.sender)
                list.append(msg.sender)
            }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !distinctSenders.isEmpty {
                    conversationFilterBar
                }

                if filteredMessages.isEmpty {
                    emptyStateView
                } else {
                    messageStreamView
                }

                Divider()

                bottomInputBar
            }
            .navigationTitle("Messages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !client.receivedMessages.isEmpty {
                        Button(role: .destructive) {
                            client.clearMessages()
                        } label: {
                            Image(systemName: "trash")
                                .foregroundColor(.secondary)
                        }
                    }
                }

                ToolbarItem(placement: .principal) {
                    VStack(spacing: 2) {
                        Text("Messages")
                            .font(.headline)
                        if client.receivedMessages.count > 0 {
                            Text("\(client.receivedMessages.count) messages")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        isComposeSheetPresented = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 18, weight: .semibold))
                    }
                }
            }
            .sheet(isPresented: $isComposeSheetPresented) {
                ComposeSMSView { recipient, body in
                    activeRecipient = recipient
                    conversationFilter = recipient
                    client.sendSMS(recipient: recipient, body: body)
                }
            }
        }
    }

    private var conversationFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "All",
                    isSelected: conversationFilter == nil
                ) {
                    conversationFilter = nil
                }

                ForEach(distinctSenders, id: \.self) { sender in
                    FilterChip(
                        title: sender,
                        isSelected: conversationFilter == sender
                    ) {
                        conversationFilter = sender
                        activeRecipient = sender
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var messageStreamView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(filteredMessages) { message in
                        MessageBubbleRow(message: message) {
                            activeRecipient = message.sender
                            isInputFocused = true
                        }
                        .id(message.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(Color(uiColor: .systemBackground))
            .onAppear {
                if let last = filteredMessages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: client.receivedMessages.count) { _ in
                if let last = filteredMessages.last {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 56))
                .foregroundColor(.accentColor.opacity(0.8))

            Text("No Messages Yet")
                .font(.title3.weight(.semibold))

            Text("Incoming carrier SMS and messages sent via Relay Bridge will appear here.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button {
                isComposeSheetPresented = true
            } label: {
                Label("Compose SMS", systemImage: "square.and.pencil")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            .padding(.top, 8)

            Spacer()
        }
    }

    private var bottomInputBar: some View {
        VStack(spacing: 6) {
            if !activeRecipient.isEmpty {
                HStack {
                    Text("To: \(activeRecipient)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.secondary)

                    Spacer()

                    Button {
                        activeRecipient = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                            .font(.caption)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
            }

            HStack(alignment: .bottom, spacing: 10) {
                if activeRecipient.isEmpty {
                    Button {
                        isComposeSheetPresented = true
                    } label: {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 24))
                            .foregroundColor(.accentColor)
                    }
                    .padding(.bottom, 6)
                }

                TextField(
                    activeRecipient.isEmpty ? "Tap 👤 to select recipient" : "Text Message",
                    text: $inputText,
                    axis: .vertical
                )
                .focused($isInputFocused)
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(uiColor: .systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                Button {
                    let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, !activeRecipient.isEmpty else { return }

                    client.sendSMS(recipient: activeRecipient, body: trimmed)
                    inputText = ""
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(canSend ? .accentColor : Color(uiColor: .systemGray4))
                }
                .disabled(!canSend)
                .padding(.bottom, 2)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .background(.bar)
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !activeRecipient.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        client.isConnected &&
        client.isAuthenticated
    }
}

private struct MessageBubbleRow: View {

    let message: SMSMessage
    let onReplyTap: () -> Void

    var body: some View {
        VStack(alignment: message.isOutgoing ? .trailing : .leading, spacing: 4) {
            if !message.isOutgoing {
                Text(message.sender)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.secondary)
                    .padding(.leading, 12)
            }

            HStack(alignment: .bottom, spacing: 6) {
                if message.isOutgoing {
                    Spacer(minLength: 48)
                }

                VStack(alignment: message.isOutgoing ? .trailing : .leading, spacing: 8) {
                    Text(message.body)
                        .font(.body)
                        .foregroundColor(message.isOutgoing ? .white : .primary)
                        .multilineTextAlignment(message.isRightToLeftText ? .trailing : .leading)
                        .environment(\.layoutDirection, message.isRightToLeftText ? .rightToLeft : .leftToRight)
                        .textSelection(.enabled)

                    if let otp = message.detectedOtpCode, !message.isOutgoing {
                        OtpChipButton(otpCode: otp)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    message.isOutgoing ?
                    Color.accentColor :
                    Color(uiColor: .systemGray5)
                )
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: 18,
                        style: .continuous
                    )
                )
                .onTapGesture {
                    onReplyTap()
                }

                if !message.isOutgoing {
                    Spacer(minLength: 48)
                }
            }

            Text(formatTime(message.date))
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .padding(.horizontal, 12)
        }
    }

    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        if Calendar.current.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
        } else {
            formatter.dateFormat = "MMM d · HH:mm"
        }
        return formatter.string(from: date)
    }
}

private struct OtpChipButton: View {

    let otpCode: String
    @State private var isCopied: Bool = false

    var body: some View {
        Button {
            UIPasteboard.general.string = otpCode
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                isCopied = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                withAnimation {
                    isCopied = false
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc.fill")
                    .font(.caption2.weight(.bold))
                Text(isCopied ? "Copied (\(otpCode))" : "Copy Code: \(otpCode)")
                    .font(.caption.weight(.semibold))
            }
            .foregroundColor(.accentColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(uiColor: .systemBackground).opacity(0.85))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct FilterChip: View {

    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor : Color(uiColor: .systemGray5))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
    }
}

private struct ComposeSMSView: View {

    @Environment(\.dismiss) private var dismiss
    @State private var recipient: String = ""
    @State private var messageBody: String = ""
    @FocusState private var isBodyFocused: Bool

    let onSend: (String, String) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("To:")
                        .font(.body.weight(.medium))
                        .foregroundColor(.secondary)

                    TextField("Phone number or contact", text: $recipient)
                        .keyboardType(.phonePad)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider()

                TextEditor(text: $messageBody)
                    .focused($isBodyFocused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxHeight: .infinity)

                Spacer()
            }
            .navigationTitle("New Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        let trimmedRecipient = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedBody = messageBody.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmedRecipient.isEmpty, !trimmedBody.isEmpty else { return }

                        onSend(trimmedRecipient, trimmedBody)
                        dismiss()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 26))
                            .foregroundColor(canSubmit ? .accentColor : Color(uiColor: .systemGray4))
                    }
                    .disabled(!canSubmit)
                }
            }
            .onAppear {
                isBodyFocused = true
            }
        }
    }

    private var canSubmit: Bool {
        !recipient.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !messageBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}