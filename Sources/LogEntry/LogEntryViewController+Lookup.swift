// LogEntryViewController+Lookup.swift
//
// The callsign lookup (QRZ, then callook.info; see CallsignLookup.swift):
// starting it, adding its details to the form and to contacts logged
// before it finished, the line under the form, and what's said (with
// the dupe, the country, the path, club numbers and the park). Also
// Say Name and Place and Say Last Contact (the Speech menu).

import AppKit

extension LogEntryViewController {

    // MARK: - Callsign lookup

    // Shows a line under the form, or hides the line when there's nothing
    // to say. Hidden, it isn't something VoiceOver can land on and hear
    // nothing (the accessibility audit flagged the empty line). It keeps
    // its space, so the log doesn't jump up and down.
    func setLookupLine(_ text: String) {
        lookupLabel.stringValue = text
        lookupLabel.isHidden = text.isEmpty
    }

    // A contact logged elsewhere (from WSJT-X) gets the lookup's details
    // too, quietly: the form and what it shows aren't touched.
    func lookUpQuietly(_ call: String, forContact id: UUID) {
        guard Settings.lookupEnabled, Callsign.looksValid(call) else { return }
        let key = CallsignLookup.lookupCall(for: call)
        Task { @MainActor [weak self] in
            if case .found(let result) = await CallsignLookup.shared.lookUp(key) {
                self?.addLookup(result, toContact: id)
            }
        }
    }

    // Returns true if a lookup started (its answer will be spoken).
    @discardableResult
    func startLookup(for call: String) -> Bool {
        guard Settings.lookupEnabled, Callsign.looksValid(call) else { return false }
        let key = CallsignLookup.lookupCall(for: call)
        // Already looked up, or being looked up.
        guard key != lookupResult?.call, !lookupsUnderWay.contains(key) else { return false }
        lookupsUnderWay.insert(key)
        lookupResult = nil
        setLookupLine("Looking up \(call)…")
        Task { @MainActor [weak self] in
            let outcome = await CallsignLookup.shared.lookUp(key)
            self?.lookupFinished(key, outcome)
        }
        return true
    }

    private func lookupFinished(_ key: String, _ outcome: CallsignLookup.Outcome) {
        lookupsUnderWay.remove(key)

        // Contacts already logged for this call get the details now.
        if let waiting = awaitingLookup.removeValue(forKey: key), case .found(let result) = outcome {
            for id in waiting { addLookup(result, toContact: id) }
        }

        // Only show and speak it if the form still has this call.
        let formCall = Callsign.normalized(callsignField.stringValue)
        guard !formCall.isEmpty, CallsignLookup.lookupCall(for: formCall) == key else { return }
        let spokenCall = Callsign.spoken(formCall)
        // A dupe goes first, on the line and in what's said.
        let dupe = dupeWarning.map { $0.shown + " " } ?? ""
        switch outcome {
        case .found(let result):
            lookupResult = result
            // Fill any empty field on the form that the lookup has an answer
            // for (Name, and Grid, State and so on if you've added them).
            for choice in formChoices {
                let field = field(for: choice.adif)
                if field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty,
                   let value = result.fields[choice.adif] {
                    field.stringValue = value
                }
            }
            let worked = workedBeforeText(for: formCall)
            let path = pathText(result)
            let entity = entityWords(for: formCall, lookupPlace: result.place)
            setLookupLine(dupe + "\(formCall): \(result.summary) \(entity.shown)\(path.shown)\(clubsShown(formCall))"
                          + "\(worked)." + findHint(for: formCall))
            let speech = [spokenCall, result.firstName, result.place.replacingOccurrences(of: ",", with: ""),
                          entity.spoken, path.spoken, clubsSpoken(formCall)]
                .filter { !$0.isEmpty }.joined(separator: ", ")
            // Needed is news: said at the brief level too.
            let neededBrief = entityText(for: formCall)?.needed.map { ", needed: \($0)" } ?? ""
            sayLookup(key, full: "\(speech). \(worked).",
                      brief: (result.firstName.isEmpty ? spokenCall : result.firstName) + neededBrief, cue: .found)
        case .notFound:
            let worked = workedBeforeText(for: formCall)
            let entity = entityWords(for: formCall, lookupPlace: "")
            setLookupLine(dupe + "\(formCall): not found. \(entity.shown)\(clubsShown(formCall))\(worked)."
                          + findHint(for: formCall))
            let clubs = clubsSpoken(formCall)
            let place = entity.spoken.isEmpty ? "" : entity.spoken + ". "
            sayLookup(key, full: "\(spokenCall), not found. \(place)\(clubs.isEmpty ? "" : clubs + ". ")\(worked).",
                      brief: "Not found." + (entityText(for: formCall)?.needed.map { " Needed: \($0)." } ?? ""),
                      cue: .notFound)
        case .failed(let message):
            if sayWhenLookedUp == key { sayWhenLookedUp = nil }
            setLookupLine(dupe + "\(formCall): lookup didn't work. \(message)")
            if !dupe.isEmpty { Alert.dupe.play() }
            Speaker.announce((dupeWarning.map { $0.spoken + " " } ?? "") + "Lookup didn't work. \(message)")
        }
    }

    // ADIF's DISTANCE (whole kilometres), from your grid to theirs, if
    // both are known and it isn't set already (GreatCircle.swift).
    static func addDistance(to qso: inout QSO) {
        guard qso["distance"].isEmpty, let path = GreatCircle.path(for: qso) else { return }
        qso["distance"] = String(Int(path.km.rounded()))
    }

    // The call in the form and the bearing to it, for Turn Rotor to
    // Station: from the profile's grid to what its lookup found. Nil if
    // there's no call, no lookup for it yet, or no position to aim at.
    func stationBearing() -> (call: String, bearing: Double)? {
        let call = Callsign.normalized(callsignField.stringValue)
        let myGrid = Settings.currentProfile.station["my_gridsquare"] ?? ""
        guard !call.isEmpty, let result = lookupResult, result.call == CallsignLookup.lookupCall(for: call),
              let path = GreatCircle.path(myGrid: myGrid, fields: result.fields) else { return nil }
        return (call, path.bearing)
    }

    // How far and which way, for the lookup line and speech, from the
    // profile's grid to what the lookup found; empty if either is unknown.
    private func pathText(_ result: LookupResult) -> (shown: String, spoken: String) {
        let myGrid = Settings.currentProfile.station["my_gridsquare"] ?? ""
        guard let path = GreatCircle.path(myGrid: myGrid, fields: result.fields) else { return ("", "") }
        return (GreatCircle.shown(km: path.km, bearing: path.bearing) + ". ",
                GreatCircle.spoken(km: path.km, bearing: path.bearing))
    }

    // The call's club numbers for the lookup line ("SKCC 12345T. ") and
    // speech ("SKCC 12345 Tribune"), or empty.
    // A park the call is spotted at comes after them (fillParkFromSpots).
    // Club numbers, the park, and a contest exchange filled in, for the
    // lookup line and speech.
    func clubsShown(_ call: String) -> String {
        let park = spottedParkText(call).shown
        // Each part ends ". ", as the park's does.
        let exchange = exchangeText(call)
        let filled = exchange.isEmpty ? "" : exchange + ". "
        guard let clubs = clubNumbers, clubs.call == call, !clubs.values.isEmpty else { return filled + park }
        return ClubNumbers.shown(clubs.values) + ". " + filled + park
    }

    func clubsSpoken(_ call: String) -> String {
        let park = spottedParkText(call).spoken
        let exchange = exchangeText(call)
        guard let clubs = clubNumbers, clubs.call == call else {
            return [exchange, park].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return [ClubNumbers.spoken(clubs.values), exchange, park].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    // Says a lookup at the level chosen for lookups, or in full if
    // Option-Command-N asked for it, and keeps it for Option-Command-N.
    private func sayLookup(_ key: String, full: String, brief: String, cue: Speaker.Cue) {
        lastLookupSpeech = (key, full)
        // A dupe is a warning: always said, first, with the lookup at its
        // chosen level after it.
        if let dupe = dupeWarning?.spoken {
            Alert.dupe.play()
            let level = sayWhenLookedUp == key ? .full : Speaker.level(for: .lookup)
            sayWhenLookedUp = nil
            switch level {
            case .full: Speaker.announce(dupe + " " + full)
            case .brief: Speaker.announce(dupe + " " + brief)
            case .sound, .off: Speaker.announce(dupe)
            }
            return
        }
        let needed = entityText(for: Callsign.normalized(callsignField.stringValue))?.needed != nil
        if sayWhenLookedUp == key {
            sayWhenLookedUp = nil
            if needed { Alert.needed.play() }
            Speaker.announce(full)
        } else {
            sayLookupSpeech(full: full, brief: brief, cue: cue, needed: needed)
        }
    }

    // A lookup said at its chosen level. A needed call (a new country,
    // band or mode; CLAUDE.md items 6 and 9) plays the needed sound in
    // place of the lookup's own, whatever the level, so it's heard even
    // with lookups set to a sound or nothing.
    func sayLookupSpeech(full: String, brief: String, cue: Speaker.Cue, needed: Bool) {
        guard needed else { return Speaker.say(.lookup, full: full, brief: brief, cue: cue) }
        Alert.needed.play()
        switch Speaker.level(for: .lookup) {
        case .full: Speaker.announce(full)
        case .brief: Speaker.announce(brief)
        case .sound, .off: break
        }
    }

    // Speech > Say Name and Place (Option-Command-N): the lookup for the
    // call in the form, in full, whatever Settings > Speech says. If it
    // hasn't been looked up yet (you're still in Callsign), it's looked
    // up now and said when the answer comes.
    @objc func sayNameAndPlace(_ sender: Any?) {
        let call = Callsign.normalized(callsignField.stringValue)
        guard Callsign.looksValid(call) else {
            return Speaker.announce(call.isEmpty ? "Type a callsign first." : "Callsign not valid.")
        }
        let key = CallsignLookup.lookupCall(for: call)
        if let last = lastLookupSpeech, last.key == key { return Speaker.announce(last.text) }
        guard Settings.lookupEnabled else {
            return Speaker.announce("\(Callsign.spoken(call)): lookups are off. \(workedBeforeText(for: call)).")
        }
        sayWhenLookedUp = key
        if !lookupsUnderWay.contains(key) { startLookup(for: call) }
        Speaker.announce("Looking up \(Callsign.spoken(call)).")
    }

    // Speech > Say Last Contact (Option-Command-L): the newest contact,
    // without moving focus (Command-I goes to it).
    @objc func sayLastContact(_ sender: Any?) {
        guard let last = logbook.contacts.last else { return Speaker.announce("No contacts logged yet.") }
        let mode = last["submode"].isEmpty ? last["mode"] : last["submode"]
        let how = [Self.spokenBand(last["band"]), mode].filter { !$0.isEmpty }.joined(separator: " ")
        let parts = [Callsign.spoken(last.call), Self.spokenUTCTime.string(from: last.timeOn) + " UTC",
                     how, last["name"]].filter { !$0.isEmpty }
        Speaker.announce("Last contact: " + parts.joined(separator: ", ") + ".")
    }

    // "14:32", for saying a contact's time.
    static let spokenUTCTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    // "New call", or "Worked 3 times before, last on 30 October 2026 on
    // 20 meters CW". Option-Command-F shows those contacts.
    private func workedBeforeText(for call: String) -> String {
        let previous = logbook.contacts.filter { $0.call == call }
        // The log is oldest first, so the last one is the most recent.
        guard let last = previous.last else { return "New call" }
        let times = previous.count == 1 ? "Worked once before" : "Worked \(previous.count) times before"
        var when = "last on \(Self.longUTCDate.string(from: last.timeOn))"
        let band = Self.spokenBand(last["band"])
        let mode = last["submode"].isEmpty ? last["mode"] : last["submode"]
        let how = [band, mode].filter { !$0.isEmpty }.joined(separator: " ")
        if !how.isEmpty { when += " on \(how)" }
        return "\(times), \(when)"
    }

    // "30 October 2026", in UTC (the log's dates are UTC). Made once.
    static let longUTCDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    // "20m" -> "20 meters" (see Bands.spoken).
    static func spokenBand(_ band: String) -> String { Bands.spoken(band) }

    // Adds a late lookup's details to a contact already logged, filling
    // only fields that are still empty.
    private func addLookup(_ result: LookupResult, toContact id: UUID) {
        guard let index = logbook.index(of: id) else { return }
        var qso = logbook.contacts[index]
        for (field, value) in result.fields where qso[field].isEmpty {
            qso[field] = value
        }
        Self.addDistance(to: &qso)
        guard qso != logbook.contacts[index] else { return }
        _ = try? logbook.update(qso)
    }
}
