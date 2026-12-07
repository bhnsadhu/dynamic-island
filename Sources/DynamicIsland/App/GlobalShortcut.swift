import Carbon

/// Carbon hot keys work without recording keystrokes or requesting Accessibility access.
final class GlobalShortcut {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private(set) var isRegistered = false

    init(action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
            guard let data else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated {
                Unmanaged<GlobalShortcut>.fromOpaque(data).takeUnretainedValue().action()
            }
            return noErr
        }, 1, &type, context, &handler)
        guard status == noErr else { return }
        let id = EventHotKeyID(signature: 0x4449534C, id: 1)
        isRegistered = RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id,
                                          GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
}
