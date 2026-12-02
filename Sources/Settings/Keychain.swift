// Keychain.swift
//
// Keeps passwords in the secret store of the system: the Mac's Keychain
// (macOS's encrypted store for passwords) or, on Linux, the GNOME keyring
// through libsecret's `secret-tool`. The QRZ.com password ("Solid Copy:
// QRZ.com"), the LoTW website password ("Solid Copy: LoTW"), the QRZ
// Logbook API key ("Solid Copy: QRZ Logbook"), the Club Log token ("Solid
// Copy: Club Log") and the eQSL password ("Solid Copy: eQSL"). They're
// never written to a settings file or log. On the Mac you can see or
// delete them in the Keychain Access app, by those names.
//
// Only the storage calls differ by system. Everything above them (the
// names, the empty-password rules, the errors) is shared.

import Foundation
#if canImport(Security)
import Security
#endif

enum Keychain {
    // The names passwords are filed under in the Keychain.
    static let service = "Solid Copy: QRZ.com"
    static let lotwService = "Solid Copy: LoTW"
    // The QRZ Logbook key has no username, so it's filed under this one.
    static let qrzLogbookService = "Solid Copy: QRZ Logbook"
    static let qrzLogbookAccount = "API key"
    // Club Log's token has no username either.
    static let clubLogService = "Solid Copy: Club Log"
    static let tokenAccount = "token"
    static let eqslService = "Solid Copy: eQSL"

    // The password saved for this username, or nil if there isn't one.
    // Off only in checks that build Settings (tools/screen-size-check):
    // they mustn't read the author's real logins, and macOS would stop
    // them to ask permission. Nothing outside this process can change it.
    static var readsAllowed = true

    static func password(for account: String, service: String = service) -> String? {
        guard readsAllowed, !account.isEmpty else { return nil }
        return storedPassword(account: account, service: service)
    }

    // Saves (or replaces) the password for this username. An empty password
    // removes it.
    static func setPassword(_ password: String, for account: String, service: String = service) throws {
        guard !account.isEmpty else { return }
        deletePassword(for: account, service: service)
        guard !password.isEmpty else { return }
        try storePassword(password, account: account, service: service)
    }

    static func deletePassword(for account: String, service: String = service) {
        removeStoredPassword(account: account, service: service)
    }
}

#if canImport(Security)

// macOS: the Keychain's generic-password items.
extension Keychain {
    fileprivate static func storedPassword(account: String, service: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    fileprivate static func storePassword(_ password: String, account: String, service: String) throws {
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrLabel as String: service,
            kSecValueData as String: Data(password.utf8),
        ]
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            throw LookupError(message: "Couldn't save the password in the Keychain: \(reason)")
        }
    }

    fileprivate static func removeStoredPassword(account: String, service: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

#else

// Linux: the GNOME keyring, through libsecret's secret-tool (the package
// libsecret-tools on Ubuntu). The password is sent in on stdin and read
// back from stdout, never put on the command line, where other programs
// could see it in the process list.
extension Keychain {
    private static let tool = "/usr/bin/secret-tool"
    private static let installHint = "Solid Copy needs secret-tool to keep passwords: install the libsecret-tools package."

    fileprivate static func storedPassword(account: String, service: String) -> String? {
        guard let run = SecretTool.run(["lookup", "service", service, "account", account]),
              run.status == 0 else { return nil }
        return run.output.isEmpty ? nil : run.output
    }

    fileprivate static func storePassword(_ password: String, account: String, service: String) throws {
        guard let run = SecretTool.run(
            ["store", "--label", service, "service", service, "account", account], input: password
        ) else { throw LookupError(message: installHint) }
        guard run.status == 0 else {
            throw LookupError(message: "Couldn't save the password in the keyring (secret-tool exit \(run.status)).")
        }
    }

    fileprivate static func removeStoredPassword(account: String, service: String) {
        _ = SecretTool.run(["clear", "service", service, "account", account])
    }

    // Runs secret-tool. nil if it isn't installed or can't start.
    private enum SecretTool {
        static func run(_ arguments: [String], input: String? = nil) -> (status: Int32, output: String)? {
            guard FileManager.default.isExecutableFile(atPath: Keychain.tool) else { return nil }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: Keychain.tool)
            process.arguments = arguments
            let stdin = Pipe(), stdout = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return nil }
            // Without a desktop keyring, secret-tool can wait for an unlock
            // prompt that never comes. Stop it after 20 seconds rather than
            // freezing Solid Copy.
            DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
                if process.isRunning { process.terminate() }
            }
            if let input {
                // Small (a password), so writing it all at once can't block.
                try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            }
            try? stdin.fileHandleForWriting.close()
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }
    }
}

#endif
