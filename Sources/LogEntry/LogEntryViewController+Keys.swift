// LogEntryViewController+Keys.swift
//
// Keys typed in the form's fields (Return, Escape, Shift-Tab, Up and
// Down in Callsign), typing, and leaving a field. Leaving Callsign is
// when a contact's call is done: it starts the lookup, the dupe check,
// and filling in club numbers, the contest exchange and a spotted park.

import AppKit

// The delegate conformances are declared here, on the same extension as
// the methods that satisfy them, rather than on the class: Swift then
// treats these methods' main-actor isolation as it did when they were in
// the class itself, so code that calls them directly (the checks in
// tools/) still compiles.
extension LogEntryViewController: NSTextFieldDelegate, NSSearchFieldDelegate {

    // MARK: - Keys typed in the fields

    // Called for special keys typed in any of the fields. Returning true
    // means "handled here"; false lets the field handle the key normally.
    func control(_ control: NSControl, textView: NSTextView,
                 doCommandBy commandSelector: Selector) -> Bool {
        if control === searchField { return searchKey(commandSelector) }
        if let field = control as? NSTextField, isParkField(field),
           parkSearch.key(commandSelector, in: field) { return true }
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            // Command-Return is the Contact menu's Log Contact, which
            // takes it before the field does; plain Return logs only if
            // Settings > Logging Form says so (Settings.logWithCommandReturnOnly).
            // A frequency or mode typed in Callsign ("14060", "CW") still
            // tunes with plain Return: that isn't logging.
            if Settings.logWithCommandReturnOnly,
               NSApp.currentEvent?.modifierFlags.contains(.command) != true,
               RadioEntry.parse(callsignField.stringValue, currentHertz: RadioMonitor.shared.reading?.hertz) == nil {
                NSSound(named: "Tink")?.play()
                Speaker.announce("Command-Return logs.")
                return true
            }
            logContact(control)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            // CW being sent: Escape stops it, and nothing else, as in
            // contest loggers (the author's choice, 17 November 2026).
            if WinKeyer.shared.stop() {
                Speaker.announce("Stopped.")
                return true
            }
            clearForm(control)
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            guard let field = control as? NSTextField else { return false }
            view.window?.makeFirstResponder(previousTabStop(before: field))
            return true
        case #selector(NSResponder.moveUp(_:)) where control === callsignField:
            return stepThroughLog(older: true)
        case #selector(NSResponder.moveDown(_:)) where control === callsignField:
            return stepThroughLog(older: false)
        default:
            return false
        }
    }

    // Called when you leave a field. Leaving Callsign starts its lookup.
    func controlTextDidEndEditing(_ notification: Notification) {
        if let field = notification.object as? NSTextField, isParkField(field) { return parkSearch.left(field) }
        if let field = notification.object as? NSTextField, field === fieldsByName["skcc"] { return checkSKCC() }
        guard (notification.object as? NSTextField) === callsignField else { return }
        callsignDone()
    }

    // A call is in Callsign: look it up, and check for a dupe.
    func callsignDone() {
        let call = Callsign.normalized(callsignField.stringValue)
        // Correcting a contact without changing its call: nothing to look
        // up, and it would only find itself as a dupe.
        if let id = correctingID, let index = logbook.index(of: id), logbook.contacts[index].call == call { return }
        dupeWarning = correctingID == nil ? dupeText(for: call) : nil
        // The contact starts now, unless this call was already started
        // (leaving Callsign again doesn't restart it).
        if correctingID == nil, Callsign.looksValid(call), startedAt?.call != call { startedAt = (call, Date()) }
        fillClubNumbers(for: call)
        fillExchange(for: call)
        fillParkFromSpots(for: call)
        let lookingUp = startLookup(for: call)
        // No lookup to say it with (lookups off, or already looked up):
        // the warning is said on its own.
        if let dupe = dupeWarning, !lookingUp {
            Alert.dupe.play()
            setLookupLine(dupe.shown + " " + lookupLabel.stringValue)
            Speaker.announce(dupe.spoken)
        }
        // With lookups off, the country (and whether it's needed) and club
        // numbers are said on their own (with a lookup, they're said with it).
        if !Settings.lookupEnabled, dupeWarning == nil, Callsign.looksValid(call) {
            let entity = entityWords(for: call, lookupPlace: "")
            let clubs = clubsSpoken(call)
            let spoken = [entity.spoken, clubs].filter { !$0.isEmpty }.joined(separator: ". ")
            if !spoken.isEmpty {
                setLookupLine("\(call): \(entity.shown)\(clubsShown(call))")
                sayLookupSpeech(full: spoken + ".", brief: spoken, cue: .found, needed: entityText(for: call)?.needed != nil)
            }
        }
        // An SKCC number typed before the call is checked now.
        if clubNumbers?.values["skcc"] == nil { checkSKCC() }
    }

    // Hunting a park you tuned to yourself (v1.6 item 1): if the call is
    // spotted at a POTA park, the park goes in (their park field if it's
    // on the form and empty, and is logged either way). It's said with
    // the lookup, or on its own if the lookup was already said, since the
    // spots may need fetching first. Not when correcting a contact, not
    // when a spot or you already gave a park.
    private func fillParkFromSpots(for call: String) {
        // A park filled in for an earlier call in this form comes out.
        if let old = spottedPark {
            if spotFields["pota_ref"] == old.reference { spotFields["pota_ref"] = nil }
            if let field = fieldsByName["pota_ref"], field.stringValue == old.reference { field.stringValue = "" }
            spottedPark = nil
        }
        guard correctingID == nil, Callsign.looksValid(call), spotFields["pota_ref"] == nil,
              (fieldsByName["pota_ref"]?.stringValue ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        else { return }
        var answeredAtOnce = true
        SpotList.shared.withRecentPOTASpots { [weak self] spots in
            guard let self, Callsign.normalized(self.callsignField.stringValue) == call,
                  self.correctingID == nil, self.spotFields["pota_ref"] == nil,
                  let spot = POTASpots.matchingPark(for: call, in: spots) else { return }
            if let field = self.fieldsByName["pota_ref"] {
                guard field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                field.stringValue = spot.reference
            }
            self.spotFields["pota_ref"] = spot.reference
            self.spottedPark = (call, spot.reference)
            // Said with the lookup unless that's already been said.
            let key = CallsignLookup.lookupCall(for: call)
            guard !answeredAtOnce, !self.lookupsUnderWay.contains(key) else { return }
            let park = self.spottedParkText(call)
            self.setLookupLine(self.lookupLabel.stringValue + " " + park.shown)
            Speaker.say(.lookup, full: park.spoken + ".", brief: spot.reference, cue: .found)
        }
        answeredAtOnce = false
    }

    // "At park US-1333 Big Pocono State Park, Pennsylvania", for the
    // lookup line (shown) and speech, or empty.
    func spottedParkText(_ call: String) -> (shown: String, spoken: String) {
        guard let park = spottedPark, park.call == Callsign.normalized(call) else { return ("", "") }
        let name = ParkList.shared.park(park.reference)?.spoken ?? park.reference
        return ("At park \(name). ", "at park \(name)")
    }

    // The call's club numbers, into any empty club field on the form.
    // An SKCC number already typed is left for checkSKCC.
    private func fillClubNumbers(for call: String) {
        guard Callsign.looksValid(call) else { clubNumbers = nil; return }
        SKCCRoster.shared.start()
        var values = ClubNumbers.numbers(for: call, in: logbook.contacts)
        for (adif, value) in values {
            guard let field = fieldsByName[adif], formChoices.contains(where: { $0.adif == adif }) else { continue }
            if field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty {
                field.stringValue = value
            } else {
                // You typed one: yours is logged, and not said as found.
                values.removeValue(forKey: adif)
            }
        }
        clubNumbers = (call, values)
    }

    // A contest log: the exchange filled in for the station, in fields
    // still empty. What they gave earlier in this contest (Contest.
    // earlierExchange), and for a CQ zone nothing else gave, their
    // country's zone (not for a country spanning several, such as the
    // US). It's only a start: what they send is what counts, and typing
    // replaces it. Said with the lookup (exchangeText). Values filled in
    // for an earlier call in this form come out first.
    private func fillExchange(for call: String) {
        if let old = filledExchange {
            for (adif, value) in old.values where fieldsByName[adif]?.stringValue == value {
                fieldsByName[adif]?.stringValue = ""
            }
            filledExchange = nil
        }
        guard correctingID == nil, Callsign.looksValid(call), let id = logbook.info.contest,
              let contest = ContestList.named(id) else { return }
        var values = Contest.earlierExchange(for: call, exchange: contest.exchange, in: logbook.contacts)
        if contest.exchange.contains("cqz"), values["cqz"] == nil, let country = Countries.shared.country(of: call),
           !country.spansZones, country.cqZone > 0 {
            values["cqz"] = String(country.cqZone)
        }
        var filled: [String: String] = [:]
        for (adif, value) in values {
            guard let field = fieldsByName[adif], field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
            else { continue }
            field.stringValue = value
            filled[adif] = value
        }
        filledExchange = filled.isEmpty ? nil : (call, filled)
    }

    // "Filled in: CQ zone 14", for the lookup line and speech, or empty.
    // In the exchange's order.
    func exchangeText(_ call: String) -> String {
        guard let filled = filledExchange, filled.call == call else { return "" }
        let order = formChoices.map(\.adif)
        let parts = filled.values.sorted { (order.firstIndex(of: $0.key) ?? 99) < (order.firstIndex(of: $1.key) ?? 99) }
            .map { adif, value in "\(LogField.all.first { $0.adif == adif }?.label ?? adif) \(value)" }
        return parts.isEmpty ? "" : "Filled in: " + parts.joined(separator: ", ")
    }

    // Leaving SKCC number (or Callsign, with one typed): is it this
    // call's? A number that's someone else's means the call or the number
    // was miscopied, so it's a warning, said with whose number it is. It
    // can still be logged (SKCC's list may be a few days behind).
    private func checkSKCC() {
        guard let field = fieldsByName["skcc"] else { return }
        let typed = field.stringValue.trimmingCharacters(in: .whitespaces).uppercased()
        if typed != field.stringValue { field.stringValue = typed }
        let call = Callsign.normalized(callsignField.stringValue)
        guard Callsign.looksValid(call),
              let shown = SKCCRoster.shared.problem(withNumber: typed, for: call),
              let spoken = SKCCRoster.shared.problem(withNumber: typed, for: call, callText: Callsign.spoken)
        else { return }
        Speaker.Cue.warning.play()
        setLookupLine(shown)
        Speaker.announce(spoken)
    }

    // Their park (or any POTA park field on the form).
    private func isParkField(_ field: NSTextField) -> Bool {
        fieldsByName.contains { ParkSearch.fields.contains($0.key) && $0.value === field }
    }

    // Called as you type. Keeps the callsign in capitals, so what you hear
    // when reviewing the field matches what will be logged.
    func controlTextDidChange(_ notification: Notification) {
        if (notification.object as? NSTextField) === searchField { return searchChanged() }
        if let field = notification.object as? NSTextField, isParkField(field) { parkSearch.textChanged(in: field) }
        if let field = notification.object as? NSTextField, field !== callsignField {
            // Typing in a radio field: keep what you type.
            if let adif = fieldsByName.first(where: { $0.value === field })?.key,
               RadioReading.fieldNames.contains(adif) {
                typedRadioFields.insert(adif)
            }
            return
        }
        // Starting a new call: check the radio now, so the contact gets
        // its frequency even if the radio was only just switched on.
        if callsignField.stringValue.count == 1 { RadioMonitor.shared.checkNow() }
        let upper = callsignField.stringValue.uppercased()
        if upper != callsignField.stringValue {
            callsignField.stringValue = upper
        }
    }
}
