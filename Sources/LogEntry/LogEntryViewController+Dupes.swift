// LogEntryViewController+Dupes.swift
//
// Dupes (a call already worked where working it again doesn't count),
// and the call's DXCC entity and whether it's needed. Both are said with
// the lookup (LogEntryViewController+Lookup.swift).

import AppKit

extension LogEntryViewController {

    // MARK: - Dupes
    //
    // A dupe is a call already worked on this band and mode, where working
    // it again doesn't count: in a contest (the profile's form has Contest),
    // the same contest in the last 4 days (none runs longer); on a park
    // activation (the profile has your park), the same park and UTC day,
    // as POTA counts them. Other profiles have no dupes: the worked-before
    // line says what's needed. A dupe can still be logged.

    private static let contestWindow: TimeInterval = 4 * 24 * 60 * 60

    // The exchange on the form now, as a contest's "dupes new exchange"
    // compares it (Contest.exchangeValues).
    private func formExchange(_ contest: Contest) -> [String: String] {
        var qso = QSO(call: "", timeOn: Date())
        for field in contest.exchange { qso[field] = onForm(field) ?? "" }
        return contest.exchangeValues(qso)
    }

    // "Dupe: W1AW worked on 20 meters CW at 14:32 UTC.", or nil.
    func dupeText(for call: String) -> (shown: String, spoken: String)? {
        guard Callsign.looksValid(call) else { return nil }
        // A contest log: its contest's rule over the whole log (the log is
        // the event), from its file, or once per band and mode if it has
        // none (Contest.swift).
        if let id = logbook.info.contest {
            let contest = ContestList.named(id) ?? Contest(id: id, name: id)
            let radio = RadioMonitor.shared.reading?.fields ?? [:]
            func now(_ adif: String) -> String {
                let typed = onForm(adif) ?? ""
                return typed.isEmpty ? radio[adif] ?? "" : typed
            }
            let band = Bands.normalized(now("band")) ?? now("band")
            guard contest.dupes == .once || !band.isEmpty,
                  let dupe = contest.dupe(of: call, band: band, mode: modeNow(), in: logbook.contacts,
                                          exchange: formExchange(contest)) else { return nil }
            let how = [Self.spokenBand(dupe["band"]), dupe["mode"]].filter { !$0.isEmpty }.joined(separator: " ")
            let rest = " worked on \(how) at " + Self.spokenUTCTime.string(from: dupe.timeOn) + " UTC."
            return ("Dupe: \(call)" + rest, "Dupe: \(Callsign.spoken(call))" + rest)
        }
        let inContest = formChoices.contains { $0.adif == "contest_id" }
        let park = Settings.currentProfile.station["my_pota_ref"] ?? ""
        // Everyday logging (CLAUDE.md item 5): the same call, band and mode
        // (CW, phone, data) on the same UTC day.
        guard inContest || !park.isEmpty else { return everydayDupe(call) }
        // The band and mode now: as typed on the form, or from the radio.
        let radio = RadioMonitor.shared.reading?.fields ?? [:]
        func now(_ adif: String) -> String {
            let typed = onForm(adif) ?? ""
            return (typed.isEmpty ? radio[adif] ?? "" : typed).uppercased()
        }
        let band = now("band"), group = Spot.group(of: modeNow())
        // Without a band or mode there's no telling, so no warning.
        guard !band.isEmpty, !group.isEmpty else { return nil }
        let contest = onForm("contest_id") ?? ""
        let today = Self.utcDay.string(from: Date())
        let cutoff = Date().addingTimeInterval(-Self.contestWindow)
        let dupe = logbook.contacts.last { qso in
            guard qso.call == call, qso["band"].uppercased() == band,
                  Spot.group(of: qso["mode"]) == group else { return false }
            if inContest { return qso.timeOn >= cutoff && qso["contest_id"] == contest }
            return qso["my_pota_ref"] == park && Self.utcDay.string(from: qso.timeOn) == today
        }
        guard let dupe else { return nil }
        let how = [Self.spokenBand(dupe["band"]), dupe["mode"]].filter { !$0.isEmpty }.joined(separator: " ")
        let rest = " worked on \(how) at " + Self.spokenUTCTime.string(from: dupe.timeOn) + " UTC."
        return ("Dupe: \(call)" + rest, "Dupe: \(Callsign.spoken(call))" + rest)
    }

    private func everydayDupe(_ call: String) -> (shown: String, spoken: String)? {
        let radio = RadioMonitor.shared.reading?.fields ?? [:]
        func now(_ adif: String) -> String {
            let typed = onForm(adif) ?? ""
            return typed.isEmpty ? radio[adif] ?? "" : typed
        }
        guard let band = Bands.normalized(now("band")) else { return nil }
        let group = Spot.group(of: modeNow())
        // Without a mode there's no telling, so no warning.
        guard !group.isEmpty else { return nil }
        let today = Self.utcDay.string(from: Date())
        guard let dupe = logbook.contacts.last(where: { qso in
            qso.call == call && qso["band"].caseInsensitiveCompare(band) == .orderedSame
                && Spot.group(of: qso["mode"]) == group
                && Self.utcDay.string(from: qso.timeOn) == today
        }) else { return nil }
        let how = [Self.spokenBand(dupe["band"]), dupe["mode"]].filter { !$0.isEmpty }.joined(separator: " ")
        let rest = " already worked today on \(how) at " + Self.spokenUTCTime.string(from: dupe.timeOn) + " UTC."
        return ("Dupe: \(call)" + rest, "Dupe: \(Callsign.spoken(call))" + rest)
    }

    // MARK: DXCC entity and "needed" (CLAUDE.md item 6)
    //
    // The call's country (DXCC entity) from cty.dat (Countries.swift), and
    // whether you need it: a new country, a new band for it, or a new mode
    // (CW, phone, data), counted from this log (WorkedCountries, as the
    // Spots window does). Said with the lookup ("Falkland Islands, needed:
    // new country"); the country goes in the contact's Country if the
    // lookup didn't give one.

    func entityText(for call: String) -> (country: String, needed: String?)? {
        guard let country = Countries.shared.country(of: call) else { return nil }
        let radio = RadioMonitor.shared.reading?.fields ?? [:]
        func now(_ adif: String) -> String {
            let typed = onForm(adif) ?? ""
            return typed.isEmpty ? radio[adif] ?? "" : typed
        }
        let needed = workedCountries.needed(country: country, band: Bands.normalized(now("band")),
                                            modeGroup: Spot.group(of: modeNow()), log: logbook.contacts)
        return (country.name, needed)
    }

    // "Falkland Islands, needed: new country. " for the line, and the same
    // for speech; empty when cty.dat doesn't know the call. A needed one
    // is always said, as news; the country alone only when the lookup
    // gave no place (otherwise every US call would add "United States").
    func entityWords(for call: String, lookupPlace: String) -> (shown: String, spoken: String) {
        guard let entity = entityText(for: call) else { return ("", "") }
        let needed = entity.needed.map { ", needed: \($0)" } ?? ""
        let shown = entity.country + needed + ". "
        let spoken = entity.needed != nil || lookupPlace.isEmpty ? entity.country + needed : ""
        return (shown, spoken)
    }

    // "2026-11-15", the UTC day, for POTA's one-contact-a-day rule.
    private static let utcDay: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()
}
