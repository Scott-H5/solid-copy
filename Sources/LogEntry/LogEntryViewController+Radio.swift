// LogEntryViewController+Radio.swift
//
// The radio on the logging form: the pop-up under the clocks that names
// the radio and switches radios, the Tuning, Offset, Power, RF gain and
// Squelch controls along the bottom, and the radio's values going into
// the form's radio fields. The controls themselves are RadioSlider.swift;
// the radio is RadioMonitor.

import AppKit

extension LogEntryViewController {

    // MARK: - Radio

    func radioChanged() {
        let text = RadioMonitor.shared.stateText
        let shown = text.isEmpty ? "No radio" : "\(RadioMonitor.shared.radioName): \(text)"
        if radioButton.numberOfItems == 0 { fillRadioButton() }
        if radioButton.itemTitle(at: 0) != shown { radioButton.item(at: 0)?.title = shown }
        let monitor = RadioMonitor.shared
        let reading = monitor.reading
        tuning.show(reading.map { "\($0.kilohertzText) kHz" } ?? "No radio",
                    spoken: reading.map { "\($0.kilohertzText) kilohertz" } ?? "no radio")
        if let hertz = monitor.offsetHertz {
            let sign = hertz > 0 ? "+" : ""
            offset.show("Offset \(sign)\(hertz) Hz",
                        spoken: hertz == 0 ? "0 hertz" : "\(hertz > 0 ? "plus" : "minus") \(abs(hertz)) hertz")
        }
        if let watts = monitor.level(.power) {
            power.show("Power \(RadioReading.wattsText(watts)) W", spoken: RadioMonitor.spoken(.power, watts))
        }
        for (slider, level, name) in [(rfGain, RadioMonitor.Level.rfGain, "RF gain"), (squelch, .squelch, "Squelch")] {
            guard let fraction = monitor.level(level) else { continue }
            slider.show("\(name) \(RadioStatus.percent(fraction))", spoken: RadioMonitor.spoken(level, fraction))
        }
        // Each control is hidden while there's nothing to show (no offset,
        // a radio that doesn't report power, squelch outside FM); focus goes
        // back to Callsign first, if it was there.
        let hide: [(RadioSlider, Bool)] = [
            (offset, monitor.offsetHertz == nil), (power, monitor.level(.power) == nil),
            (rfGain, monitor.level(.rfGain) == nil), (squelch, monitor.level(.squelch) == nil),
        ]
        for (slider, hidden) in hide where slider.isHidden != hidden {
            if hidden, view.window?.firstResponder === slider { focusCallsign() }
            slider.isHidden = hidden
        }
        let status = monitor.reading == nil ? "" : monitor.status?.shown ?? ""
        if radioStatusLabel.stringValue != status { radioStatusLabel.stringValue = status }
        // Hidden when empty, so VoiceOver doesn't land on nothing.
        radioStatusLabel.isHidden = status.isEmpty
        fillRadioFields()
    }

    // Radio > Tune (Command-T): focus to the tuning control.
    @objc func focusTuning(_ sender: Any?) {
        guard !radioBar.isHidden else { return Speaker.announce("No radio set up. Add one in Settings, Radio.") }
        view.window?.makeFirstResponder(tuning)
    }

    // The pop-up's menu: the label, then each radio and No Radio (the one
    // in use ticked), then Radio Settings. Hidden when you have no radios,
    // so VoiceOver doesn't land on something with nothing to offer (it
    // keeps its space; see setLookupLine).
    func fillRadioButton() {
        let label = radioButton.numberOfItems > 0 ? radioButton.itemTitle(at: 0) : "No radio"
        radioButton.removeAllItems()
        radioButton.addItem(withTitle: label)
        for item in RadioMenu.choices(withShortcuts: false) { radioButton.menu?.addItem(item) }
        radioButton.menu?.addItem(.separator())
        radioButton.menu?.addItem(NSMenuItem(title: "Radio Settings…", action: RadioMenu.editRadio, keyEquivalent: ""))
        radioButton.isHidden = Settings.radios.isEmpty
        radioBar.isHidden = Settings.radios.isEmpty
    }

    // Puts the radio's values in the form's radio fields, except ones
    // you've typed in and the one you're in (it would change under you).
    func fillRadioFields() {
        guard let reading = RadioMonitor.shared.reading else { return }
        let editing = (view.window?.firstResponder as? NSText)?.delegate as? NSTextField
        for (adif, value) in reading.fields where !typedRadioFields.contains(adif) {
            guard let field = fieldsByName[adif], field !== editing, field.stringValue != value else { continue }
            field.stringValue = value
        }
    }
}
