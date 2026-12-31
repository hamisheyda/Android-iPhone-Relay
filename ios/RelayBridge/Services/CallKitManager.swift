import Foundation
import CallKit
import AVFoundation

final class CallKitManager: NSObject, CXProviderDelegate {

    static let shared = CallKitManager()

    private let provider: CXProvider
    private let callController = CXCallController()

    private var callUUIDMap: [String: UUID] = [:]
    private var uuidToCallIdMap: [UUID: String] = [:]
    private var pendingOutgoingUUID: UUID?
    private let lock = NSLock()

    private override init() {
        let config = CXProviderConfiguration()
        config.localizedName = "Relay Bridge"
        config.supportsVideo = false
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.phoneNumber, .generic]
        config.iconTemplateImageData = nil

        self.provider = CXProvider(configuration: config)
        super.init()
        self.provider.setDelegate(self, queue: nil)
    }

    func startOutgoingCall(recipient: String) {
        let trimmed = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let handle = CXHandle(type: .phoneNumber, value: trimmed)
        let callUUID = UUID()

        lock.lock()
        pendingOutgoingUUID = callUUID
        lock.unlock()

        let startCallAction = CXStartCallAction(call: callUUID, handle: handle)
        startCallAction.isVideo = false

        let transaction = CXTransaction(action: startCallAction)
        callController.request(transaction) { error in
            if let error = error {
                print("[CallKitManager] Error requesting CXStartCallAction: \(error.localizedDescription)")
            } else {
                print("[CallKitManager] Requested CXStartCallAction for \(trimmed) (UUID: \(callUUID))")
            }
        }
    }

    func handleOutgoingCallStarted(callId: String, recipient: String) {
        lock.lock()
        if let uuid = pendingOutgoingUUID {
            callUUIDMap[callId] = uuid
            uuidToCallIdMap[uuid] = callId
            pendingOutgoingUUID = nil
            lock.unlock()
            provider.reportOutgoingCall(with: uuid, connectedAt: Date())
            print("[CallKitManager] Linked outgoing call \(callId) to UUID: \(uuid)")
        } else {
            let uuid = UUID()
            callUUIDMap[callId] = uuid
            uuidToCallIdMap[uuid] = callId
            lock.unlock()
            provider.reportOutgoingCall(with: uuid, connectedAt: Date())
            print("[CallKitManager] Created fallback outgoing call mapping for \(callId) (UUID: \(uuid))")
        }
    }

    func reportIncomingCall(callId: String, callerNumber: String, callerName: String? = nil) {
        let uuid = UUID()

        lock.lock()
        callUUIDMap[callId] = uuid
        uuidToCallIdMap[uuid] = callId
        lock.unlock()

        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .phoneNumber, value: callerNumber)
        update.localizedCallerName = (callerName?.isEmpty == false) ? callerName : callerNumber
        update.hasVideo = false
        update.supportsDTMF = false
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false

        provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
            if let error = error {
                print("[CallKitManager] Error reporting incoming call \(callId): \(error.localizedDescription)")
                self?.cleanup(callId: callId, uuid: uuid)
            } else {
                print("[CallKitManager] Successfully reported incoming call \(callId) (UUID: \(uuid))")
            }
        }
    }

    func reportCallEnded(callId: String, reason: CXCallEndedReason = .remoteEnded) {
        lock.lock()
        guard let uuid = callUUIDMap[callId] else {
            lock.unlock()
            print("[CallKitManager] No active CallKit UUID found for callId: \(callId)")
            return
        }
        callUUIDMap.removeValue(forKey: callId)
        uuidToCallIdMap.removeValue(forKey: uuid)
        lock.unlock()

        provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
        print("[CallKitManager] Reported call ended for \(callId) with reason \(reason.rawValue)")
    }

    // MARK: - CXProviderDelegate

    func providerDidReset(_ provider: CXProvider) {
        lock.lock()
        callUUIDMap.removeAll()
        uuidToCallIdMap.removeAll()
        pendingOutgoingUUID = nil
        lock.unlock()
        print("[CallKitManager] Provider did reset, cleared active calls")
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: Date())
        let recipient = action.handle.value

        print("[CallKitManager] Performing CXStartCallAction to: \(recipient)")
        Task { @MainActor in
            WebSocketClient.shared.sendStartCall(recipient: recipient)
        }
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        lock.lock()
        let callId = uuidToCallIdMap[action.callUUID]
        lock.unlock()

        if let callId = callId {
            print("[CallKitManager] User answered call on iPhone: \(callId)")
            Task { @MainActor in
                WebSocketClient.shared.sendAnswerCall(callId: callId)
            }
            action.fulfill()
        } else {
            print("[CallKitManager] Unknown UUID for answer action: \(action.callUUID)")
            action.fail()
        }
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        lock.lock()
        let callId = uuidToCallIdMap[action.callUUID]
        if let callId = callId {
            callUUIDMap.removeValue(forKey: callId)
            uuidToCallIdMap.removeValue(forKey: action.callUUID)
        }
        if pendingOutgoingUUID == action.callUUID {
            pendingOutgoingUUID = nil
        }
        lock.unlock()

        if let callId = callId {
            print("[CallKitManager] User ended/rejected call on iPhone: \(callId)")
            Task { @MainActor in
                WebSocketClient.shared.sendRejectCall(callId: callId)
            }
            action.fulfill()
        } else {
            print("[CallKitManager] End action for untracked call UUID: \(action.callUUID)")
            Task { @MainActor in
                WebSocketClient.shared.sendRejectCall(callId: "active-call-id")
            }
            action.fulfill()
        }
    }

    private func cleanup(callId: String, uuid: UUID) {
        lock.lock()
        callUUIDMap.removeValue(forKey: callId)
        uuidToCallIdMap.removeValue(forKey: uuid)
        lock.unlock()
    }
}