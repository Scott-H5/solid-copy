// WorkedCountries.swift
//
// Remembers which countries, bands and modes are in the log, so a DX spot
// can say whether it's needed. It's log logic only (no network), which is
// why it lives apart from DXCluster.swift, the network connection.

import Foundation

// Which countries, and which bands and modes for each, are in the log, for
// "needed": a DX spot is needed if its country has never been worked, or
// not on that band, or not in that kind of mode. Kept up to date as you
// log: contacts added since last time are counted on; anything else (an
// edit, a delete, an import) counts the log again.
@MainActor
final class WorkedCountries {
    private var countries: Set<String> = []
    private var bands: Set<String> = []
    private var modes: Set<String> = []
    private var counted = 0
    private var lastID: UUID?

    // Count the log again (when cty.dat has just arrived, say).
    func reset() { counted = 0 }

    // "new country", "new band", "new mode", or nil if not needed.
    func needed(_ spot: Spot, country: Country?, log: [QSO]) -> String? {
        needed(country: country, band: spot.band, modeGroup: spot.modeGroup, log: log)
    }

    // The same for the call in the logging form (CLAUDE.md item 6), with
    // the band and mode it's on now. Mode groups as Spot.group: CW,
    // Phone, Data.
    func needed(country: Country?, band: String?, modeGroup: String, log: [QSO]) -> String? {
        guard let country else { return nil }
        update(log)
        if !countries.contains(country.name) { return "new country" }
        if let band, !band.isEmpty, !bands.contains(country.name + " " + band.lowercased()) { return "new band" }
        if !modeGroup.isEmpty, !modes.contains(country.name + " " + modeGroup) { return "new mode" }
        return nil
    }

    private func update(_ log: [QSO]) {
        let appended = counted > 0 && log.count >= counted && log[counted - 1].id == lastID
        if !appended {
            countries = []
            bands = []
            modes = []
            counted = 0
        }
        let table = Countries.shared
        for qso in log[counted...] {
            guard let name = table.country(of: qso.call)?.name else { continue }
            countries.insert(name)
            if !qso["band"].isEmpty { bands.insert(name + " " + qso["band"].lowercased()) }
            let group = Spot.group(of: qso["mode"])
            if !group.isEmpty { modes.insert(name + " " + group) }
        }
        counted = log.count
        lastID = log.last?.id
    }
}
