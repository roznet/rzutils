//
//  File.swift
//  
//
//  Created by Brice Rosenzweig on 10/03/2023.
//

import Foundation
import RZUtils

public struct SecureKeyChainItem {
    public enum SecureKeyChainItemError : Error {
        case itemNotFound
        case invalidData
        case unhandledError(status: OSStatus)
    }
   
    private let service : String // service identifier
    private let accessGroup: String? //
    /// Optional `kSecAttrAccessible` value (e.g.
    /// `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`). When set, it is applied
    /// on add/update so the item is bound to this device and excluded from
    /// backups/iCloud-Keychain migration. `nil` preserves the prior default
    /// behavior (system default accessibility) for existing callers.
    private let accessible: CFString?

    public let key : String // Will use account for the key
    public var value : Data? {
        get {
            return try? self.readItem()
        }
        set {
            if let val = newValue {
                // Try update first so an existing item is replaced in place.
                // SecItemAdd on a duplicate returns errSecDuplicateItem, which
                // doesn't surface as itemNotFound — landing in a bare catch and
                // silently dropping the write. Update→add avoids that path.
                do {
                    try self.updateItem(item: val)
                }catch (SecureKeyChainItemError.itemNotFound){
                    do {
                        try self.addItem(item: val)
                    }catch{

                    }
                }catch{

                }
            }else{
                do {
                    try self.deleteItem()
                }catch{

                }
            }
        }
    }

    public init(key : String, service : String, accessGroup : String? = nil, accessible : CFString? = nil){
        self.service = service
        self.key = key
        self.accessGroup = accessGroup
        self.accessible = accessible
    }
    
    /// Which keychain a query goes to. On iOS there is only one. On macOS,
    /// `.dataProtection` is the iOS-style keychain (honours `accessible`,
    /// access groups, no per-app ACL prompts) and is what items are written
    /// to; `.legacy` is the file-based login keychain that items were written
    /// to before, read only to migrate them.
    enum Keychain {
        case dataProtection
        case legacy
    }

    var query : [String: Any] {
        return self.query(in: .dataProtection)
    }

    func query(in keychain: Keychain) -> [String: Any] {
        var rv : [String : Any] = [:]
        rv[ kSecClass as String] = kSecClassGenericPassword
        rv[ kSecAttrAccount as String] = key
        rv[ kSecAttrService as String] = service
        if let accessGroup = self.accessGroup {
            rv[ kSecAttrAccessGroup as String] = accessGroup
        }
        #if os(macOS)
        if keychain == .dataProtection {
            rv[ kSecUseDataProtectionKeychain as String] = kCFBooleanTrue
        }
        #endif
        return rv
    }

    /// Reads the item. On macOS, an item found only in the legacy keychain is
    /// moved to the data protection keychain: re-saved there, then deleted
    /// from the legacy one, so existing users stay signed in.
    func readItem() throws -> Data {
        do {
            return try readItem(in: .dataProtection)
        } catch SecureKeyChainItemError.itemNotFound {
            #if os(macOS)
            let data = try readItem(in: .legacy)
            if (try? self.store(item: data, in: .dataProtection)) != nil {
                try? self.deleteItem(in: .legacy)
            }
            return data
            #else
            throw SecureKeyChainItemError.itemNotFound
            #endif
        } catch SecureKeyChainItemError.unhandledError(let status) where status == errSecMissingEntitlement {
            // A build without an application identifier (unsigned, ad-hoc)
            // cannot use the data protection keychain at all.
            return try readItem(in: .legacy)
        }
    }

    func readItem(in keychain: Keychain) throws -> Data {
        var query = self.query(in: keychain)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnAttributes as String] = kCFBooleanTrue
        query[kSecReturnData as String] = kCFBooleanTrue
        
        var item : CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status != errSecItemNotFound else { throw SecureKeyChainItemError.itemNotFound }
        guard status == errSecSuccess else { throw SecureKeyChainItemError.unhandledError(status: status) }
        
        guard let existingItem = item as? [String : Any],
              let itemData = existingItem[kSecValueData as String] as? Data
        else {
            throw SecureKeyChainItemError.invalidData
        }
        return itemData
    }

    /// Update, or add when there is nothing to update.
    private func store(item: Data, in keychain: Keychain) throws {
        do {
            try self.updateItem(item: item, in: keychain)
        } catch SecureKeyChainItemError.itemNotFound {
            try self.addItem(item: item, in: keychain)
        }
    }

    func addItem(item : Data) throws {
        do {
            try addItem(item: item, in: .dataProtection)
        } catch SecureKeyChainItemError.unhandledError(let status) where status == errSecMissingEntitlement {
            try addItem(item: item, in: .legacy)
        }
    }

    func addItem(item : Data, in keychain: Keychain) throws {
        var query = self.query(in: keychain)
        query[ kSecValueData as String] = item
        if let accessible = self.accessible {
            query[ kSecAttrAccessible as String] = accessible
        }
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw SecureKeyChainItemError.unhandledError(status: status)}
    }
    
    /// Deletes the item, on macOS from both keychains so a legacy copy
    /// cannot come back through `readItem`'s migration.
    func deleteItem() throws {
        #if os(macOS)
        try? deleteItem(in: .legacy)
        #endif
        do {
            try deleteItem(in: .dataProtection)
        } catch SecureKeyChainItemError.unhandledError(let status) where status == errSecMissingEntitlement {
            // Nothing can be there; the legacy copy is already gone.
        }
    }

    func deleteItem(in keychain: Keychain) throws {
        let query = self.query(in: keychain)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SecureKeyChainItemError.unhandledError(status: status)}
    }
    
    func updateItem(item : Data) throws {
        do {
            try updateItem(item: item, in: .dataProtection)
        } catch SecureKeyChainItemError.itemNotFound {
            #if os(macOS)
            // A value written now supersedes one still in the legacy keychain.
            try? deleteItem(in: .legacy)
            #endif
            throw SecureKeyChainItemError.itemNotFound
        } catch SecureKeyChainItemError.unhandledError(let status) where status == errSecMissingEntitlement {
            try updateItem(item: item, in: .legacy)
        }
    }

    func updateItem(item : Data, in keychain: Keychain) throws {
        let query = self.query(in: keychain)
        var attributes : [String:Any] = [:]
        attributes[kSecValueData as String] = item
        attributes[kSecAttrAccount as String] = key
        if let accessible = self.accessible {
            attributes[kSecAttrAccessible as String] = accessible
        }

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        guard status != errSecItemNotFound else { throw SecureKeyChainItemError.itemNotFound }
        guard status == errSecSuccess else { throw SecureKeyChainItemError.unhandledError(status: status)}
    }
}

@propertyWrapper
public struct CodableSecureStorage<Key : RawRepresentable<String>, Type : Codable> {
    private var keyChainItem : SecureKeyChainItem
    
    public init(key : Key, service : String, accessGroup : String? = nil, accessible : CFString? = nil){
        self.keyChainItem = SecureKeyChainItem(key: key.rawValue, service: service, accessGroup: accessGroup, accessible: accessible)
    }
    
    public var wrappedValue : Type? {
        get {
            if let data = self.keyChainItem.value,
               let decoded = try? JSONDecoder().decode(Type.self, from: data) {
                return decoded
            }
            return nil
        }
        set {
            if newValue != nil, let data = try? JSONEncoder().encode(newValue) {
                self.keyChainItem.value = data
            }else{
                self.keyChainItem.value = nil
            }
        }
    }
}

@propertyWrapper
public struct UserStorage<Key : RawRepresentable<String>, Type> {
    private let key : String
    private let defaultValue : Type
    public init(key : Key, defaultValue : Type){
        self.key = key.rawValue
        self.defaultValue = defaultValue
    }
    
    public var wrappedValue : Type {
        get {
            UserDefaults.standard.object(forKey: key) as? Type ?? defaultValue
        }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
        }
    }
}

@propertyWrapper
public struct OptionalCodableStorage<Key : RawRepresentable<String>, Type : Codable> {
    private let key : String
    
    public init(key : Key){
        self.key = key.rawValue
    }
    
    public var wrappedValue : Type? {
        get {
            if let data = UserDefaults.standard.data(forKey: key),
               let decoded = try? JSONDecoder().decode(Type.self, from: data) {
                return decoded
            }
            return nil
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            }else{
                UserDefaults.standard.set(nil, forKey: key)
            }
        }
    }
}
@propertyWrapper
public struct CodableStorage<Key : RawRepresentable<String>, Type : Codable> {
    private let key : String
    private let defaultValue : Type
    
    public init(key : Key, defaultValue : Type){
        self.key = key.rawValue
        self.defaultValue = defaultValue
    }
    
    public var wrappedValue : Type {
        get {
            if let data = UserDefaults.standard.data(forKey: key),
               let decoded = try? JSONDecoder().decode(Type.self, from: data) {
                return decoded
            }
            return defaultValue
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            }else{
                UserDefaults.standard.set(defaultValue, forKey: key)
            }
        }
    }
}

@propertyWrapper
public struct UnitStorage<Key : RawRepresentable<String>,UnitType : Dimension> {
    private let key : String
    private let defaultValue : UnitType
    public init(key : Key, defaultValue : UnitType){
        self.key = key.rawValue
        self.defaultValue = defaultValue
    }
    
    public var wrappedValue : UnitType {
        get {
            if let gcUnitKey = UserDefaults.standard.object(forKey: key) as? String{
                return (GCUnit(forKey: gcUnitKey)?.foundationUnit as? UnitType) ?? defaultValue
            }else{
                return defaultValue
            }
        }
        set {
            if let gcUnit = newValue.gcUnit {
                UserDefaults.standard.set(gcUnit.key, forKey: key)
            }
        }
    }
}


@propertyWrapper
public struct EnumStorage<Key : RawRepresentable<String>, Type : RawRepresentable > {
    private let key : String
    private let defaultValue : Type

    public init(key : Key, defaultValue : Type){
        self.key = key.rawValue
        self.defaultValue = defaultValue
    }
    
    public var wrappedValue : Type {
        get {
            if let raw = UserDefaults.standard.object(forKey: key) as? Type.RawValue {
                return Type(rawValue: raw) ?? defaultValue
            }else{
                return defaultValue
            }
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }

}

