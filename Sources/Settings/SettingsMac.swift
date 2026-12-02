// SettingsMac.swift
//
// The Settings that only the Mac's windows use: how much is spoken, the
// sounds, and the electronic card's design. They're kept out of Settings.swift
// so the portable core (Settings.swift) builds without AppKit, Speaker,
// Alert or ElectronicCard. The Linux version will have its own.

import Foundation

extension Settings {
    // How much is said for each adjustable kind of message (Settings >
    // Speech). Everything is said in full until you change it.
    static func speechLevel(for kind: Speaker.Kind) -> Speaker.Level {
        let saved = defaults.string(forKey: "speech." + kind.rawValue).flatMap(Speaker.Level.init(rawValue:))
        return saved.flatMap { kind.levels.contains($0) ? $0 : nil } ?? .full
    }

    static func setSpeechLevel(_ level: Speaker.Level, for kind: Speaker.Kind) {
        defaults.set(level.rawValue, forKey: "speech." + kind.rawValue)
    }

    // Settings > Speech, Sounds (Tone.swift): the sound for a dupe and for
    // "needed", by its saved name. A name no longer offered gets the
    // standard one.
    static func alertSound(for alert: Alert) -> String {
        let saved = defaults.string(forKey: "sound." + alert.rawValue) ?? ""
        return Alert.choices.contains { $0.id == saved } ? saved : alert.standard
    }
    static func setAlertSound(_ id: String, for alert: Alert) {
        defaults.set(id, forKey: "sound." + alert.rawValue)
    }

    static var cardDesign: ElectronicCard.Design {
        ElectronicCard.Design(fields: cardFields, details: cardDetails, message: cardMessage,
                              pictureDescription: cardPictureDescription, hasPicture: cardPictureFile != nil)
    }

    // MARK: - Your QSL card (Settings > QSL Card, ElectronicCard.swift)
    // Shared by every log and profile, like your logins: it's your card.

    // The fields on it, in order (ElectronicCard.choices ids).
    static var cardFields: [String] {
        get {
            let known = Set(ElectronicCard.choices.map(\.id))
            return (defaults.stringArray(forKey: "card.fields") ?? ElectronicCard.standardFields)
                .filter(known.contains)
        }
        set { defaults.set(newValue, forKey: "card.fields") }
    }

    // Your three lines under your call: name, QTH, and anything else
    // (club numbers, say).
    static var cardDetails: [String] {
        get { (0..<3).map { defaults.string(forKey: "card.details\($0)") ?? "" } }
        set {
            for index in 0..<3 {
                let line = newValue.indices.contains(index) ? newValue[index] : ""
                defaults.set(line.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "card.details\(index)")
            }
        }
    }

    // Said on a card whose contact has no QSL message of its own.
    static var cardMessage: String {
        get { defaults.string(forKey: "card.message") ?? "Thanks for the contact." }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "card.message") }
    }

    static var cardPictureDescription: String {
        get { defaults.string(forKey: "card.pictureDescription") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "card.pictureDescription") }
    }

    // Your picture, made ready when chosen (ElectronicCard.preparedPicture):
    // Application Support/Solid Copy/Card Picture.jpg. Nil if there's none.
    static var cardPictureFile: URL? {
        guard let url = try? LogList.baseFolder().appendingPathComponent("Card Picture.jpg"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
}
