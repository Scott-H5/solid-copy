// LogEntryViewController+Undo.swift
//
// Undo and Redo for logging a contact and for clearing the form: what
// the form holds (FormState), putting it back, and taking a contact
// back out of the log. Kept apart from LogEntryViewController.swift so
// the undo steps can be read together, in the order they happen.

import AppKit

extension LogEntryViewController {

    // MARK: - Undo for logging and clearing
    //
    // Command-Z (Edit > Undo) right after logging takes the contact back
    // out of the log and puts what you'd typed back in the form, so a
    // wrong call or report is one key to fix: correct it and press Return
    // again. After Clear Form (Escape or Command-K) it brings the cleared
    // text back. Redo (Shift-Command-Z) does the step again.
    //
    // These share the window's undo list with typing, edits and deletes,
    // so Undo always takes back the most recent thing, whatever it was.
    // The menu item says which ("Undo Log Contact").

    // What the form holds: the call, every field by ADIF name, the radio
    // fields you'd typed in, and the lookup and its line.
    struct FormState {
        var call: String
        var fields: [String: String]
        var typedRadioFields: Set<String>
        var lookupResult: LookupResult?
        var lookupLine: String
        // True when there's nothing to bring back: no call, and every
        // field at its starting value (set by formState).
        var isEmpty = false
    }

    func formState() -> FormState {
        let fields = fieldsByName.mapValues(\.stringValue)
        let starting = Dictionary(formChoices.map { ($0.adif, $0.startingValue) }, uniquingKeysWith: { a, _ in a })
        let call = callsignField.stringValue
        let isEmpty = call.trimmingCharacters(in: .whitespaces).isEmpty
            && fields.allSatisfy { $0.value == (starting[$0.key] ?? "") }
        return FormState(call: call, fields: fields, typedRadioFields: typedRadioFields,
                         lookupResult: lookupResult, lookupLine: lookupLabel.stringValue, isEmpty: isEmpty)
    }

    // Puts the form back as it was and goes to Callsign. Fields added to
    // the form since are left as they are.
    private func restoreForm(_ state: FormState) {
        correctingID = nil
        dupeWarning = nil
        callsignField.stringValue = state.call
        for (adif, value) in state.fields { fieldsByName[adif]?.stringValue = value }
        typedRadioFields = state.typedRadioFields
        lookupResult = state.lookupResult
        setLookupLine(state.lookupLine)
        // Radio fields you hadn't typed in follow the radio, as usual.
        fillRadioFields()
        logTable.showAllContacts()
        focusCallsign()
    }

    func registerUndoLog(_ id: UUID, form: FormState) {
        undoManager?.registerUndo(withTarget: self) { $0.unlog(id, form: form) }
        undoManager?.setActionName("Log Contact")
    }

    // Undo of logging: out of the log, back into the form.
    private func unlog(_ id: UUID, form: FormState) {
        // Gone already (deleted, say): nothing to take out, and the undo
        // list moves on.
        guard let index = logbook.index(of: id) else {
            return Speaker.announce("That contact is no longer in the log.")
        }
        let qso: QSO
        do {
            qso = try logbook.remove(at: index)
        } catch {
            Speaker.announce("Not undone. \(error.localizedDescription)")
            NSSound.beep()
            return
        }
        // A lookup still under way mustn't add its details to it now.
        for key in awaitingLookup.keys { awaitingLookup[key]?.removeAll { $0 == id } }
        restoreForm(form)
        // Redo logs it again: the same contact, time and all.
        undoManager?.registerUndo(withTarget: self) { $0.relog(qso, at: index, form: form) }
        undoManager?.setActionName("Log Contact")
        Speaker.announce("\(Callsign.spoken(qso.call)) taken out of the log and back in the form. "
            + "\(logbook.countText) in the log.")
    }

    // Redo of logging: the contact goes back where it was, the form empties.
    private func relog(_ qso: QSO, at index: Int, form: FormState) {
        do {
            try logbook.insert(qso, at: index)
        } catch {
            Speaker.announce("Not logged. \(error.localizedDescription)")
            NSSound.beep()
            return
        }
        logTable.showAllContacts()
        resetForm()
        focusCallsign()
        registerUndoLog(qso.id, form: form)
        Speaker.say(.logging, full: "Logged \(Callsign.spoken(qso.call)) again. \(logbook.countText) in the log.",
                    brief: "Logged again.", cue: .logged)
    }

    // Undo of Clear Form. Redo clears it again.
    func unclear(_ form: FormState) {
        restoreForm(form)
        undoManager?.registerUndo(withTarget: self) { $0.clearForm(nil) }
        undoManager?.setActionName("Clear Form")
        Speaker.announce("Form back.")
    }
}
