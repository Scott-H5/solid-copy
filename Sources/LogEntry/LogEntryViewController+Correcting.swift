// LogEntryViewController+Correcting.swift
//
// Correcting a logged contact from the form: Up and Down in an empty
// Callsign step through the log, Return saves the correction, and
// Undo puts the old contact back.

import AppKit

extension LogEntryViewController {

    // MARK: - Correcting a logged contact
    //
    // Up Arrow in an empty Callsign brings the newest contact into the form;
    // Up again goes to the one before, Down to the one after, and Down past
    // the newest gives an empty form again. Return saves the correction to
    // that same contact (its time, radio and station are kept); Escape
    // leaves it as it was. Command-Z undoes a correction. The log
    // highlights the contact being corrected. Fields not on the form are
    // corrected in Edit Contact.

    // Up or Down in Callsign. Returns false (so the key does what it
    // usually does) when there's a new contact being typed.
    func stepThroughLog(older: Bool) -> Bool {
        if let id = correctingID {
            guard let index = logbook.index(of: id) else {
                resetForm()
                Speaker.announce("That contact is no longer in the log. New contact.")
                return true
            }
            if formDiffers(from: logbook.contacts[index]) {
                NSSound.beep()
                Speaker.announce("Changed. Return saves, Escape leaves it as it was.")
                return true
            }
            let next = index + (older ? -1 : 1)
            if next < 0 {
                NSSound.beep()
                Speaker.announce("Oldest contact.")
            } else if next >= logbook.contacts.count {
                resetForm()
                Speaker.announce("New contact.")
            } else {
                startCorrecting(at: next)
            }
            return true
        }
        guard older, formState().isEmpty, !logbook.contacts.isEmpty else { return false }
        startCorrecting(at: logbook.contacts.count - 1)
        return true
    }

    // Puts a logged contact in the form to correct.
    private func startCorrecting(at index: Int) {
        let qso = logbook.contacts[index]
        resetForm()
        correctingID = qso.id
        callsignField.stringValue = qso.call
        for choice in formChoices { field(for: choice.adif).stringValue = qso[choice.adif] }
        // Its radio fields are what was logged, not what the radio says now.
        typedRadioFields = RadioReading.fieldNames
        let mode = qso["submode"].isEmpty ? qso["mode"] : qso["submode"]
        let how = [qso["band"], mode].filter { !$0.isEmpty }.joined(separator: " ")
        let time = Self.spokenUTCTime.string(from: qso.timeOn) + " UTC"
        setLookupLine("Correcting \(qso.call), logged \(Self.longUTCDate.string(from: qso.timeOn)) \(time)"
            + (how.isEmpty ? "" : ", \(how)")
            + ". Return saves, Escape leaves it as it was, Up and Down go to other contacts.")
        logTable.highlight(id: qso.id)
        // Selected, so typing replaces the call (rule 3).
        callsignField.currentEditor()?.selectAll(nil)
        let spokenHow = [Self.spokenBand(qso["band"]), mode].filter { !$0.isEmpty }.joined(separator: " ")
        let parts = [Callsign.spoken(qso.call), time, spokenHow, qso["name"]].filter { !$0.isEmpty }
        Speaker.announce("Correcting " + parts.joined(separator: ", ") + ".")
    }

    // True if anything on the form differs from the contact.
    private func formDiffers(from qso: QSO) -> Bool {
        Callsign.normalized(callsignField.stringValue) != qso.call
            || formChoices.contains { field(for: $0.adif).stringValue != qso[$0.adif] }
    }

    // Return while correcting: the form's fields go into the contact.
    func saveCorrection(_ id: UUID, call: String) {
        // The log's copy now, which a late lookup may have added to.
        guard let index = logbook.index(of: id) else {
            NSSound.beep()
            return Speaker.announce("Not saved: that contact is no longer in the log. Escape clears the form.")
        }
        let old = logbook.contacts[index]
        var updated = old
        updated.call = call
        for choice in formChoices {
            let typed = field(for: choice.adif).stringValue
            // QSO notes with line breaks (from Edit Contact) show on one line
            // here, so the field may not match them exactly. If you didn't
            // change them, keep the contact's own notes rather than lose the breaks.
            if choice.adif == "notes", typed == old.notes || typed == old.notes.replacingOccurrences(of: "\n", with: " ") {
                continue
            }
            updated[choice.adif] = typed
        }
        // The band in ADIF's terms, as when logging; one that isn't a band
        // is kept as typed rather than lost.
        for adif in ["band", "band_rx"] {
            if let band = Bands.normalized(updated[adif]) { updated[adif] = band }
        }
        // A new call: the old one's lookup details go, except ones on the
        // form (you may have typed them), and the new call is looked up.
        let callChanged = call != old.call
        if callChanged {
            let onForm = Set(formChoices.map(\.adif))
            for name in LookupResult.filledFields where !onForm.contains(name) { updated[name] = "" }
            if let result = lookupResult, result.call == CallsignLookup.lookupCall(for: call) {
                for (field, value) in result.fields where updated[field].isEmpty { updated[field] = value }
            }
            Self.addDistance(to: &updated)
        }
        guard updated != old else {
            resetForm()
            focusCallsign()
            return Speaker.announce("No changes. New contact.")
        }
        guard replaceContact(with: updated) else { return }
        let key = CallsignLookup.lookupCall(for: call)
        if callChanged, lookupResult?.call != key, Settings.lookupEnabled {
            awaitingLookup[key, default: []].append(id)
            startLookup(for: call)
        }
        resetForm()
        focusCallsign()
        Speaker.say(.logging, full: "Corrected \(Callsign.spoken(call)).", brief: "Corrected.", cue: .logged)
    }

    // Saves a new version of a logged contact, and teaches Undo to put the
    // old one back (and Redo the new). Returns false if it couldn't save.
    @discardableResult
    private func replaceContact(with updated: QSO) -> Bool {
        guard let index = logbook.index(of: updated.id) else {
            Speaker.announce("That contact is no longer in the log.")
            return false
        }
        let old = logbook.contacts[index]
        do {
            try logbook.update(updated)
        } catch {
            Speaker.announce("Not saved. \(error.localizedDescription)")
            NSSound.beep()
            return false
        }
        undoManager?.registerUndo(withTarget: self) { controller in
            guard controller.replaceContact(with: old) else { return }
            let what = controller.undoManager?.isUndoing == true ? "Correction undone for" : "Corrected again"
            Speaker.announce("\(what) \(Callsign.spoken(old.call)).")
        }
        undoManager?.setActionName("Correct Contact")
        return true
    }
}
