// LogEntryViewController+Spots.swift
//
// Using a spot: Return in the Spots window tunes the radio and fills
// in the form. AppDelegate points the Spots window's onUse here.

import AppKit

extension LogEntryViewController {

    // MARK: - Using a spot
    //
    // Return in the Spots window: the radio goes to the spot's frequency
    // and mode, and the form gets its call and park, with focus in
    // Callsign. Add the reports and press Return to log. What was in the
    // form is cleared (Command-Z brings it back).
    func useSpot(_ spot: Spot) {
        let before = formState()
        resetForm()
        if !before.isEmpty {
            undoManager?.registerUndo(withTarget: self) { $0.unclear(before) }
            undoManager?.setActionName("Clear Form")
        }
        callsignField.stringValue = spot.call
        if !spot.reference.isEmpty {
            spotFields[spot.referenceField] = spot.reference
            fieldsByName[spot.referenceField]?.stringValue = spot.reference
        }
        let monitor = RadioMonitor.shared
        if let reading = monitor.reading {
            monitor.tune(toHertz: spot.hertz)
            if let mode = spot.radioMode, mode.uppercased() != reading.mode.uppercased() {
                monitor.change("M \(mode) 0") { _ in }
            }
        } else {
            // No radio: the spot's frequency, band and mode are logged, as
            // if typed.
            var fields = ["freq": RadioReading(hertz: spot.hertz, mode: "").megahertzText]
            if let band = spot.band { fields["band"] = band }
            if !spot.mode.isEmpty { fields["mode"] = spot.mode == "PHONE" ? "SSB" : spot.mode }
            for (adif, value) in fields {
                spotFields[adif] = value
                if let field = fieldsByName[adif] {
                    field.stringValue = value
                    typedRadioFields.insert(adif)
                }
            }
        }
        view.window?.makeKeyAndOrderFront(nil)
        focusCallsign()
        let park = spot.reference.isEmpty ? "" : spot.source == "SOTA" ? ", summit \(spot.reference)"
            : ", " + (ParkList.shared.park(spot.reference)?.spoken
            ?? [spot.reference, spot.parkName].filter { !$0.isEmpty }.joined(separator: " "))
        let tuned = monitor.reading == nil ? "" : " Tuned to \(RadioReading.trimmedMegahertz(spot.hertz)) \(spot.mode)."
        Speaker.announce("\(Callsign.spoken(spot.call))\(park).\(tuned)")
        // Looked up and checked for a dupe, as if typed.
        callsignDone()
    }
}
