import Carbon.HIToolbox

/// Глобальные горячие клавиши через Carbon RegisterEventHotKey —
/// работает без Accessibility-разрешений и без зависимостей.
final class HotKeyManager {
    static let shared = HotKeyManager()

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var hotKeyIDs: [UInt32] = []
    private var actionsByID: [UInt32: () -> Void] = [:]

    private init() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event,
                                           EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID),
                                           nil,
                                           MemoryLayout<EventHotKeyID>.stride,
                                           nil,
                                           &hotKeyID)
            guard status == noErr else { return noErr }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                manager.actionsByID[hotKeyID.id]?()
            }
            return noErr
        }, 1, &eventType, selfPtr, nil)
    }

    func register(keyCode: UInt32, modifiers: UInt32, id: UInt32, action: @escaping () -> Void) {
        var hotKeyRef: EventHotKeyRef?
        let signature = OSType(0x544E4950) // 'TNIP'
        let status = RegisterEventHotKey(keyCode, modifiers,
                                         EventHotKeyID(signature: signature, id: id),
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr else {
            NSLog("Tomass: не удалось зарегистрировать хоткей id=\(id), osstatus=\(status)")
            return
        }
        hotKeyRefs.append(hotKeyRef)
        hotKeyIDs.append(id)
        actionsByID[id] = action
    }

    /// Снимает регистрацию хоткея с указанным id (для перенастройки на лету)
    func unregister(id: UInt32) {
        guard let index = hotKeyIDs.firstIndex(of: id) else { return }
        if let ref = hotKeyRefs[index] {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.remove(at: index)
        hotKeyIDs.remove(at: index)
        actionsByID.removeValue(forKey: id)
    }
}
