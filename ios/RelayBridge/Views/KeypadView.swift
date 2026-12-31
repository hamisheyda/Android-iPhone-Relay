import SwiftUI

struct KeypadView: View {

    @EnvironmentObject private var client: WebSocketClient
    @State private var enteredNumber: String = ""

    private let keyRows: [[(digit: String, letters: String)]] = [
        [("1", ""), ("2", "ABC"), ("3", "DEF")],
        [("4", "GHI"), ("5", "JKL"), ("6", "MNO")],
        [("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ")],
        [("*", ""), ("0", "+"), ("#", "")]
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                numberDisplaySection

                keypadGridSection

                callControlsSection

                Spacer(minLength: 20)
            }
            .padding(.horizontal, 24)
            .navigationTitle("Keypad")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var numberDisplaySection: some View {
        VStack(spacing: 8) {
            Text(enteredNumber.isEmpty ? " " : enteredNumber)
                .font(.system(size: 36, weight: .regular, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(height: 48)
                .textSelection(.enabled)

            if !enteredNumber.isEmpty {
                Text("Tap 📞 to call via Android SIM")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .transition(.opacity)
            } else {
                Text(" ")
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
    }

    private var keypadGridSection: some View {
        VStack(spacing: 16) {
            ForEach(0..<keyRows.count, id: \.self) { rowIndex in
                HStack(spacing: 24) {
                    ForEach(keyRows[rowIndex], id: \.digit) { item in
                        KeypadButton(
                            digit: item.digit,
                            letters: item.letters,
                            onTap: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                enteredNumber.append(item.digit)
                            },
                            onLongPress: {
                                if item.digit == "0" {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    enteredNumber.append("+")
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    private var callControlsSection: some View {
        HStack(spacing: 24) {
            Color.clear
                .frame(width: 76, height: 76)

            Button {
                let trimmed = enteredNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }

                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                CallKitManager.shared.startOutgoingCall(recipient: trimmed)
            } label: {
                Image(systemName: "phone.fill")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 76, height: 76)
                    .background(canPlaceCall ? Color(uiColor: .systemGreen) : Color(uiColor: .systemGray4))
                    .clipShape(Circle())
            }
            .disabled(!canPlaceCall)

            if !enteredNumber.isEmpty {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    _ = enteredNumber.popLast()
                } label: {
                    Image(systemName: "delete.left.fill")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 76, height: 76)
                }
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                        UINotificationFeedbackGenerator().notificationOccurred(.warning)
                        enteredNumber.removeAll()
                    }
                )
            } else {
                Color.clear
                    .frame(width: 76, height: 76)
            }
        }
        .padding(.top, 8)
    }

    private var canPlaceCall: Bool {
        !enteredNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        client.isConnected &&
        client.isAuthenticated
    }
}

private struct KeypadButton: View {

    let digit: String
    let letters: String
    let onTap: () -> Void
    let onLongPress: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 1) {
                Text(digit)
                    .font(.system(size: 34, weight: .regular, design: .rounded))
                    .foregroundColor(.primary)

                if !letters.isEmpty {
                    Text(letters)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)
                        .tracking(1.5)
                } else {
                    Text(" ")
                        .font(.system(size: 10, weight: .bold))
                }
            }
            .frame(width: 76, height: 76)
            .background(Color(uiColor: .systemGray5))
            .clipShape(Circle())
        }
        .buttonStyle(KeypadPressableStyle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                onLongPress()
            }
        )
    }
}

private struct KeypadPressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.75 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}