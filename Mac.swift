import AppKit
import Security
import Carbon

enum Vault {
    static func query(_ service: Service) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"local.voxa.screenguide",
         kSecAttrAccount as String:service.rawValue]
    }
    static func store(_ key: String, _ service: Service) throws {
        var q = query(service)
        let values = [kSecValueData as String:Data(key.utf8)]
        var status = SecItemUpdate(q as CFDictionary,values as CFDictionary)
        if status == errSecItemNotFound {
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            q[kSecValueData as String] = Data(key.utf8)
            status = SecItemAdd(q as CFDictionary,nil)
        }
        if status != errSecSuccess { throw Issue("Keychain write failed (\(status)).") }
    }
    static func load(_ service: Service) throws -> String {
        var q = query(service)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item) == errSecSuccess,
              let data = item as? Data, let key = String(data:data,encoding:.utf8)
        else { throw Issue("No accessible key for this provider.") }
        return key
    }
    static func delete(_ service: Service) throws {
        let code = SecItemDelete(query(service) as CFDictionary)
        if code != errSecSuccess && code != errSecItemNotFound { throw Issue("Keychain deletion failed.") }
    }
}

extension Notification.Name { static let halt = Notification.Name("VoxaStop") }
extension Notification.Name { static let talk = Notification.Name("VoxaTalk") }
final class StopKey {
    private var talkRef: EventHotKeyRef?
    var voiceRegistered: Bool { talkRef != nil }
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    func register() -> Bool {
        if ref != nil && talkRef != nil { return true }
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        if handler == nil {
            let code = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID(signature:0,id:0)
                guard let event, GetEventParameter(event,EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),nil,numericCast(MemoryLayout<EventHotKeyID>.size),nil,&id) == noErr,
                    id.signature == 0x41455448, (id.id == 1 || id.id == 2) else { return OSStatus(eventNotHandledErr) }
                NotificationCenter.default.post(name:id.id == 1 ? .halt : .talk,object:nil)
                return noErr
            },1,&spec,nil,&handler)
            if code != noErr { return false }
        }
        if talkRef == nil {
            _ = RegisterEventHotKey(UInt32(kVK_Space),UInt32(controlKey | optionKey),
                EventHotKeyID(signature:0x41455448,id:2),GetApplicationEventTarget(),0,&talkRef)
        }
        if ref != nil { return true }
        return RegisterEventHotKey(UInt32(kVK_ANSI_Period),UInt32(cmdKey | optionKey),
            EventHotKeyID(signature:0x41455448,id:1),GetApplicationEventTarget(),0,&ref) == noErr
    }
    deinit {
        if let talkRef { UnregisterEventHotKey(talkRef) }
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
