// LogEntryViewController.swift
//
// The main window's contents: the clocks, the logging form, the log table,
// and the details panel for the selected contact.
//
// The form is Callsign, then the fields you choose in Settings > Logging
// Form (Name, RST sent, RST received and Comment to begin with), in your
// order. Each can be a Tab stop or not; fields that aren't are still on
// screen and filled in by lookups, but Tab skips them. Changing the
// choices in Settings rebuilds the form at once, keeping what's typed.
//
// What it does, matching the accessibility contract:
//   - Callsign has focus when the window opens (rule 1).
//   - Tab goes through Callsign and the form's Tab stops, then back to
//     Callsign. Shift-Tab goes the other way (rule 2). The log table isn't
//     in this loop, so it never slows down logging; Command-I goes to it.
//     Name starts as not a Tab stop, because lookups fill it in (rule 7).
//   - Return in any field logs the contact, resets the form and goes back
//     to Callsign (rule 4). Escape clears the form (rule 5).
//   - Logging is announced, with the call spoken letter by letter
//     (rules 9 and 10).
//   - Leaving the Callsign field looks the call up (QRZ, then
//     callook.info; see CallsignLookup.swift). The result appears on a
//     line under the form and is spoken once, briefly (rule 11). Focus
//     never moves (rule 8). Name is filled in only if you haven't typed
//     one. If you log before the lookup finishes, the details are added to
//     that contact when they arrive.
//
// Contacts are saved to the log file the moment they're logged (see
// Logbook.swift). If saving fails, the form keeps what you typed.
//
// This file holds the stored properties, building the window, logging
// and clearing, and building the form. The rest is in extensions beside
// it, one file per job, so each stays short enough to read (a reviewer's
// suggestion, 3 December 2026, when this file neared 2,000 lines):
//   +Undo.swift        Undo and Redo of logging and clearing
//   +Radio.swift       the radio pop-up, the controls along the bottom
//   +Search.swift      the log's heading, Search the Log, Find This Call
//   +Keys.swift        keys typed in the fields, leaving Callsign
//   +Spots.swift       using a spot from the Spots window
//   +Correcting.swift  correcting a logged contact from the form
//   +Dupes.swift       dupes, and the DXCC entity and "needed"
//   +Lookup.swift      the callsign lookup and what it says
// Swift's `private` only reaches the same file, so what those files
// share with this one is internal (no access word); the rest stays
// private.

import AppKit

@MainActor
// The form's text field delegate methods are in +Keys.swift, which
// declares NSTextFieldDelegate and NSSearchFieldDelegate with them (see there).
final class LogEntryViewController: NSViewController, NSMenuItemValidation {

    // All logged contacts, shared with the log table.
    // The log in use; `use` swaps in another (File > Open Log).
    private(set) var logbook: Logbook

    init(logbook: Logbook) {
        self.logbook = logbook
        super.init(nibName: nil, bundle: nil)
    }

    // Required by AppKit for windows loaded from files, which this app
    // doesn't use.
    required init?(coder: NSCoder) { fatalError("Not used") }

    // The log table under the form. The menus send it commands too.
    private(set) lazy var logTable = LogTableViewController(logbook: logbook)
    // Told each contact logged on the form (automatic uploads,
    // AutoUploader.swift).
    var onLogged: ((UUID) -> Void)?

    // The details panel under the log, for the selected contact.
    private let details = ContactDetailsViewController()

    // The Callsign field, always first and always a Tab stop. Each field
    // has a visible label and the same spoken name (rule 16).
    let callsignField = FormTextField(string: "")

    // The other fields, made as needed and kept by ADIF name, so text you've
    // typed survives the form being rebuilt.
    private(set) var fieldsByName: [String: NSTextField] = [:]

    // The form as it is now: each field after Callsign, and whether Tab
    // stops on it.
    private(set) var formChoices: [FormFieldChoice] = []
    // Their labels when the form was built, so renaming a club field in
    // Settings > Clubs rebuilds it with the new name.
    private var formLabels: [String] = []

    // The grid holding the form, and the stack it sits in (so it can be
    // swapped for a new grid when the choices change).
    private var formGrid = NSGridView()
    private var mainStack: NSStackView?
    // What the window scrolls when it's short (see loadView).
    private var formScroll: NSScrollView?
    private var focusWatch: NSKeyValueObservation?

    func field(for adif: String) -> NSTextField {
        if let field = fieldsByName[adif] { return field }
        let field = FormTextField(string: "")
        field.setAccessibilityLabel(LogField.named(adif)?.label ?? adif)
        // Signal reports take only a sign and digits (SignalReport.swift).
        if SignalReportFormatter.fields.contains(adif) { field.formatter = SignalReportFormatter() }
        field.delegate = self
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        fieldsByName[adif] = field
        return field
    }



    // The heading over the log, with the number of contacts in it.
    let logHeading = NSTextField(labelWithString: "")

    // MARK: Search

    // "Search the log", just above the log (Command-F). Not in the form's
    // Tab order, so it never slows down logging.
    let searchField = NSSearchField()
    // Runs the search, and says how many match, once you pause typing.
    var searchAnnouncement: Task<Void, Never>?

    // MARK: Callsign lookup

    // The line under the form that shows what the lookup found.
    let lookupLabel = NSTextField(wrappingLabelWithString: "")
    // Calls being looked up now. Each lookup runs to the end (they're
    // short and limited by a timeout), so a contact logged before its
    // lookup finished still gets its details, even if you've moved on to
    // the next call.
    var lookupsUnderWay: Set<String> = []
    // What the last lookup said in full, for Option-Command-N to repeat
    // however much was said at the time (Settings > Speech).
    var lastLookupSpeech: (key: String, text: String)?
    // A lookup Option-Command-N started or is waiting for: said in full
    // when it finishes.
    var sayWhenLookedUp: String?
    // The latest result for the call in the form.
    var lookupResult: LookupResult?
    // Contacts logged before their lookup finished, by the call being
    // looked up: the details are added to each when they arrive.
    var awaitingLookup: [String: [UUID]] = [:]
    // The contact being corrected from the form (Up Arrow in an empty
    // Callsign), or nil when the form is for a new contact.
    var correctingID: UUID?
    // Their park (POTA_REF) searches POTA's park list (ParkSearch.swift).
    let parkSearch = ParkSearch()
    // Fields from a spot that aren't on the form (its park, and its
    // frequency, band and mode when there's no radio), logged with the
    // contact. Cleared with the form.
    var spotFields: [String: String] = [:]
    // The park filled in because the call is spotted at one on POTA
    // (fillParkFromSpots), so changing the call can take it back out.
    var spottedPark: (call: String, reference: String)?
    // When the contact started: the moment its call was done (leaving
    // Callsign, or a spot filling it), as MacLoggerDX does. Logging it
    // makes that the start (TIME_ON) and the moment of logging the end
    // (TIME_OFF), so a contact has both (the author, 23 November 2026).
    var startedAt: (call: String, at: Date)?
    // Club numbers for the call in Callsign (ClubNumbers.swift): from
    // SKCC's list and your log, worked out when you leave Callsign. Put
    // in empty form fields then, and logged in fields not on the form.
    var clubNumbers: (call: String, values: [String: String])?
    // In a contest log, the exchange filled in for the call in Callsign
    // (fillExchange), so it can come out again if the call changes.
    var filledExchange: (call: String, values: [String: String])?
    // "Dupe: W1AW worked …" for the call in the form, shown and (call
    // spelled out) spoken, said first with its lookup (accessibility
    // contract, rule 12), or nil.
    var dupeWarning: (shown: String, spoken: String)?
    // Countries worked in this log, for "needed" (LogEntryViewController
    // +Dupes.swift). Stored here: an extension can't hold stored properties.
    let workedCountries = WorkedCountries()

    // MARK: Radio

    // The radio pop-up under the clocks. Its label is the radio in use and
    // what it's doing, "Kenwood TS-590SG: 7.025241 MHz, CW, 40m, 5 W" (or
    // what's wrong); its menu switches to another radio. Hidden until you
    // have a radio. (A "pull-down" pop-up: the first menu item is the
    // label, so the label can say more than the item chosen.)
    let radioButton = NSPopUpButton(frame: .zero, pullsDown: true)
    // Along the bottom: the Tuning and Offset controls (Command-T, then
    // Tab; see RadioSlider.swift) and the radio's
    // other settings, "Keyer 18 WPM, RIT off, AGC fast, ...". Hidden until
    // you have a radio.
    let tuning = RadioSlider(
        name: "Tuning", help: "Up and Down tune 100 hertz, with Shift 10, with Option 1 kilohertz. "
            + "Tab goes to Offset, Escape back to Callsign.",
        steps: (RadioMonitor.tuningStep, RadioMonitor.fineTuningStep, RadioMonitor.coarseTuningStep))
    // The RIT or XIT offset. Hidden if the radio doesn't report one.
    let offset = RadioSlider(
        name: "Offset", help: "The RIT or XIT offset. Up and Down change it 10 hertz, with Option 100. "
            + "Delete clears it. Escape goes back to Callsign.",
        steps: (10, 10, 100))
    // Power (in tenths of a watt, so Shift can step 0.1 W), RF gain and
    // squelch (in percent). Each hidden if the radio doesn't report it;
    // squelch only shows in FM.
    let power = RadioSlider(
        name: "Power", help: "Transmit power. Up and Down change it 1 watt, with Shift a tenth, with Option 5. "
            + "Escape goes back to Callsign.",
        steps: (10, 1, 50))
    let rfGain = RadioSlider(
        name: "RF gain", help: "Up and Down change it 5 percent, with Shift 1, with Option 20. "
            + "Escape goes back to Callsign.",
        steps: (5, 1, 20))
    let squelch = RadioSlider(
        name: "Squelch", help: "FM squelch. Up and Down change it 5 percent, with Shift 1, with Option 20. "
            + "Escape goes back to Callsign.",
        steps: (5, 1, 20))
    // The controls Tab goes round, in order (those shown).
    private var radioSliders: [RadioSlider] { [tuning, offset, power, rfGain, squelch] }
    let radioStatusLabel = NSTextField(wrappingLabelWithString: "")
    private(set) var radioBar: NSStackView!

    // Radio fields you've typed in since the form was last cleared. The
    // radio doesn't change these: what you type wins.
    var typedRadioFields: Set<String> = []
    // The call warned about having no band (see logContact): Return again
    // logs it anyway.
    private var noBandWarnedFor: String?

    // MARK: - Building the window

    override func loadView() {
        // The spoken name VoiceOver reads when the field has focus.
        callsignField.setAccessibilityLabel("Callsign")
        // The form reports Return, Escape and typing to this object.
        callsignField.delegate = self
        callsignField.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        // A larger, fixed-width font for the call, so 0 and O are distinct.
        callsignField.font = .monospacedSystemFont(ofSize: 18, weight: .medium)
        let grid = makeFormGrid()

        logHeading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        logHeading.setAccessibilityRole(.staticText)

        // The table is a "child" of this view controller, so it's part of
        // the same window and gets keyboard commands in the right order.
        addChild(logTable)
        logTable.onLeave = { [weak self] in self?.focusCallsign() }

        // The details panel: Tab in the log goes there, Escape or
        // Shift-Tab comes back, and it follows the log's selection.
        addChild(details)
        logTable.onTab = { [weak self] in self?.details.focus() }
        // Shift-Tab in the log steps back to the form's last field.
        logTable.onBackTab = { [weak self] in
            guard let self else { return }
            self.view.window?.makeFirstResponder(self.tabStops.last ?? self.callsignField)
        }
        logTable.onSelectionChange = { [weak self] qso in
            guard let self else { return }
            let count = self.logTable.selectionCount
            if count > 1 {
                self.details.showMessage("\(count) contacts selected. Delete removes them all.")
            } else {
                self.details.show(qso)
            }
        }
        logTable.onShownChange = { [weak self] in
            guard let self else { return }
            // When the log stops showing a search (Escape, or Find This
            // Call), empty the search field to match.
            if self.logTable.searchFilter == nil, !self.searchField.stringValue.isEmpty {
                self.searchField.stringValue = ""
            }
            self.updateLogHeading()
        }
        details.onLeave = { [weak self] in self?.logTable.focusTable() }
        let detailsHeading = NSTextField(labelWithString: "Details")
        detailsHeading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)

        // UTC and local time across the top.
        let clocks = ClockBar()

        lookupLabel.preferredMaxLayoutWidth = 700

        searchField.placeholderString = "Search the log (Command-F)"
        searchField.setAccessibilityLabel("Search the log")
        searchField.delegate = self
        searchField.widthAnchor.constraint(equalToConstant: 360).isActive = true

        tuning.onStep = { RadioMonitor.shared.tune(by: $0) }
        offset.onStep = { RadioMonitor.shared.changeOffset(by: $0) }
        offset.onClear = { RadioMonitor.shared.clearOffset() }
        power.onStep = { RadioMonitor.shared.changeLevel(.power, by: Double($0) / 10) }
        rfGain.onStep = { RadioMonitor.shared.changeLevel(.rfGain, by: Double($0) / 100) }
        squelch.onStep = { RadioMonitor.shared.changeLevel(.squelch, by: Double($0) / 100) }
        // Tab goes on to the next control shown, and from the last back to
        // Callsign; Shift-Tab goes back, and from Tuning to Callsign;
        // Escape goes to Callsign.
        for slider in radioSliders {
            slider.onLeave = { [weak self, weak slider] leaving in
                guard let self, let slider, let index = radioSliders.firstIndex(of: slider) else { return }
                let shown = { (other: RadioSlider) in !other.isHidden }
                let next: RadioSlider?
                switch leaving {
                case .escape: next = nil
                case .tab: next = radioSliders[(index + 1)...].first(where: shown)
                case .backTab: next = radioSliders[..<index].last(where: shown)
                }
                if let next { view.window?.makeFirstResponder(next) } else { focusCallsign() }
            }
        }
        radioStatusLabel.preferredMaxLayoutWidth = 520
        radioBar = NSStackView(views: [tuning, offset, power, rfGain, squelch, radioStatusLabel])
        radioBar.spacing = 16
        radioBar.alignment = .centerY
        radioBar.detachesHiddenViews = false

        let stack = NSStackView(views: [clocks, radioButton, grid, lookupLabel, searchField, logHeading, logTable.view,
                                        detailsHeading, details.view, radioBar])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(20, after: radioButton)
        stack.setCustomSpacing(20, after: lookupLabel)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        // Hidden parts keep their place (see setLookupLine).
        stack.detachesHiddenViews = false
        mainStack = stack

        // The window scrolls up and down when it's shorter than everything
        // in it, so it fits any screen: a small laptop with Displays set to
        // Larger Text has about 570 points of height, and the form and log
        // need about 750 (measured 24 November 2026; before this, the
        // bottom of the window was off the screen and couldn't be reached).
        // With room to spare nothing scrolls, and the log takes the extra
        // height: the stack is held to the window's height more firmly
        // than the log keeps its size, but less firmly than everything
        // keeps the room it needs (content hugging 250 < 500 < compression
        // resistance 750).
        let holder = FlippedView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(stack)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = holder
        // VoiceOver doesn't hear this scroll area: the form's controls are
        // right in the window, as they were before it scrolled, with no
        // scroll area to interact with first. It still scrolls for anyone
        // looking, and VoiceOver scrolls to its cursor by itself. (The log
        // keeps its own scroll area, as every table does.)
        scroll.setAccessibilityElement(false)
        let clip = scroll.contentView
        let fill = holder.heightAnchor.constraint(equalTo: clip.heightAnchor)
        fill.priority = NSLayoutConstraint.Priority(500)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: holder.topAnchor),
            stack.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            holder.topAnchor.constraint(equalTo: clip.topAnchor),
            holder.widthAnchor.constraint(equalTo: clip.widthAnchor),
            holder.heightAnchor.constraint(greaterThanOrEqualTo: clip.heightAnchor),
            fill,
        ])
        view = scroll
        formScroll = scroll

        // The log fills the window's width, and takes any extra height
        // when the window is made bigger.
        logTable.view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        logTable.view.setContentHuggingPriority(.defaultLow, for: .vertical)
        details.view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        observeLogbook()
        // Rebuild the form when its fields change in Settings, and the
        // radio pop-up's menu when the radios do. (The menu a moment later:
        // choosing a radio from this very menu lands here, and its items
        // mustn't be thrown away while macOS is still handling the choice.)
        NotificationCenter.default.addObserver(forName: Settings.didChange, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildFormIfChanged() }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.fillRadioButton() } }
        }
        // The radio's frequency, mode and power, as they change.
        NotificationCenter.default.addObserver(forName: RadioMonitor.didChange, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.radioChanged() }
        }
        parkSearch.show = { [weak self] in self?.setLookupLine($0) }
        updateLogHeading()
        resetForm()
        radioChanged()
    }

    // When the window is short enough to scroll, keep whatever has focus
    // in view, so Tab never moves to a control off the screen. (VoiceOver
    // scrolls to its cursor anyway; this is for keyboard users who look.)
    // NSWindow's firstResponder can be observed; a text field being typed
    // in shows as the window's field editor, whose delegate is the field.
    override func viewDidAppear() {
        super.viewDidAppear()
        guard focusWatch == nil, let window = view.window else { return }
        focusWatch = window.observe(\.firstResponder, options: [.new]) { [weak self] window, _ in
            MainActor.assumeIsolated { self?.scrollToFocus(in: window) }
        }
    }

    func scrollToFocus(in window: NSWindow) {
        guard let scroll = formScroll, let holder = scroll.documentView else { return }
        var focused = window.firstResponder as? NSView
        if let editor = focused as? NSTextView, editor.isFieldEditor, let field = editor.delegate as? NSView {
            focused = field
        }
        // Inside the log or the details, scroll to the table as a whole
        // (its own scrolling looks after the row).
        while let view = focused, let outer = view.enclosingScrollView, outer !== scroll { focused = outer }
        guard let view = focused, view.isDescendant(of: holder) else { return }
        view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -8))
    }

    // MARK: - Commands (also reachable from the Contact menu)

    // Saves the contact, resets the form and goes back to Callsign.
    @objc func logContact(_ sender: Any?) {
        // A frequency or mode typed in Callsign ("14060", "CW", "14.050
        // CW"): tune or change mode, rather than log (see RadioControl.swift).
        // A frequency alone gets the band plan's usual mode there, if
        // Settings > Radio says so (BandPlan.usualMode).
        if let entry = RadioEntry.parse(callsignField.stringValue, currentHertz: RadioMonitor.shared.reading?.hertz) {
            callsignField.stringValue = ""
            let monitor = RadioMonitor.shared
            switch entry {
            case .frequency(let hertz):
                if Settings.typedFrequencyMode, let reading = monitor.reading,
                   let mode = BandWarning.shared.plan.usualMode(at: hertz, radioMode: reading.mode) {
                    monitor.tuneAndSay(toHertz: hertz, mode: mode)
                } else {
                    monitor.tuneAndSay(toHertz: hertz)
                }
            case .mode(let mode): monitor.setMode(mode)
            case .frequencyAndMode(let hertz, let mode): monitor.tuneAndSay(toHertz: hertz, mode: mode)
            }
            return
        }
        let call = Callsign.normalized(callsignField.stringValue)
        guard Callsign.looksValid(call) else {
            focusCallsign()
            Speaker.announce(call.isEmpty ? "Enter a callsign first." : "Callsign not valid.")
            return
        }
        // A park field must hold parks, not a half-typed search.
        for choice in formChoices where ParkSearch.fields.contains(choice.adif) {
            let park = field(for: choice.adif)
            guard parkSearch.resolve(park, label: LogField.named(choice.adif)?.label ?? "Park") else {
                view.window?.makeFirstResponder(park)
                return
            }
        }
        if let id = correctingID { return saveCorrection(id, call: call) }

        // The form as typed, for Undo to put back.
        let typed = formState()
        let now = Date()
        var qso = QSO(call: call, timeOn: Self.startTime(startedAt, call: call, now: now))
        // Every field on the form, by its ADIF name.
        for choice in formChoices {
            qso[choice.adif] = field(for: choice.adif).stringValue
        }
        // The end, now, unless End date or time were typed on the form.
        if qso["qso_date_off"].isEmpty, qso["time_off"].isEmpty {
            let stamp = QSO.adifTimestamp.string(from: now).split(separator: " ")
            qso["qso_date_off"] = String(stamp[0])
            qso["time_off"] = String(stamp[1])
        }
        // Your station, from the profile in use (callsign, grid, park, ...).
        for (field, value) in Settings.currentProfile.station where !value.isEmpty {
            qso[field] = value
        }
        // The radio's latest frequency, band, mode and power (read within
        // the last second), for the radio fields you didn't type in.
        if let reading = RadioMonitor.shared.reading {
            for (field, value) in reading.fields where !typedRadioFields.contains(field) {
                qso[field] = value
            }
        }
        // From a spot: its park, and without a radio its frequency, band
        // and mode, for fields still empty.
        for (field, value) in spotFields where qso[field].isEmpty { qso[field] = value }
        // A serial sent by CW ({NR}) with Serial sent off the form.
        if qso["stx"].isEmpty, let serialSent { qso["stx"] = serialSent }
        // Club numbers (SKCC, FISTS, ...), for fields still empty.
        if let clubs = clubNumbers, clubs.call == call {
            for (field, value) in clubs.values where qso[field].isEmpty { qso[field] = value }
        }
        // What the lookup found, for fields you didn't fill in yourself.
        if let result = lookupResult, result.call == CallsignLookup.lookupCall(for: call) {
            for (field, value) in result.fields where qso[field].isEmpty {
                qso[field] = value
            }
        }
        Self.addDistance(to: &qso)
        // Where the antenna pointed (ADIF's ANT_AZ), if a rotor is set up
        // and its heading was read in the last 2 minutes (RotorControl).
        if qso["ant_az"].isEmpty, RotorControl.shared.isOn, let heading = RotorControl.shared.recentHeading {
            qso["ant_az"] = String(Int(heading.rounded()) % 360)
        }
        // Its country from cty.dat, if the lookup didn't give one.
        if qso["country"].isEmpty, let country = Countries.shared.country(of: call) { qso["country"] = country.name }
        // The band in ADIF's terms: "20" (or "20 meters", or "14.058"
        // typed in Band) is LoTW's "20m". Anything else isn't a band.
        guard let band = Bands.normalized(qso["band"]) else {
            Speaker.Cue.warning.play()
            view.window?.makeFirstResponder(field(for: "band"))
            Speaker.announce("Band \(qso["band"]) isn't a band. Type it like 20m, or a frequency like 14.058.")
            return
        }
        qso["band"] = band
        // Receive band likewise, if it's on the form; one that isn't a
        // band is left out rather than sent to LoTW to be refused.
        if !qso["band_rx"].isEmpty { qso["band_rx"] = Bands.normalized(qso["band_rx"]) ?? "" }
        // A frequency without a band (typed, with no radio): the band
        // follows from it.
        if qso["band"].isEmpty, let megahertz = Double(qso["freq"]), megahertz > 0,
           let band = Bands.name(forHertz: Int((megahertz * 1_000_000).rounded())) {
            qso["band"] = band
        }
        // No band at all: most likely the radio dropped without your
        // noticing (the author's VE6BBP, December 2025, logged while another
        // logger had the radio). LoTW won't take a contact without one, and
        // awards need it. Warn once; Return again logs it anyway.
        if qso["band"].isEmpty, noBandWarnedFor != call {
            noBandWarnedFor = call
            Speaker.Cue.warning.play()
            let radio = RadioMonitor.shared.reading == nil ? "The radio isn't connected. " : ""
            Speaker.announce("No band. \(radio)Type the band or frequency, or press \(Settings.logKeyWords) again to log without it.")
            return
        }
        do {
            try logbook.add(qso)
        } catch {
            // Not saved: keep everything in the form so nothing is lost,
            // and say what went wrong.
            Speaker.announce("Not saved. \(error.localizedDescription)")
            NSSound.beep()
            return
        }

        // If the lookup hasn't finished (or hasn't started), its details
        // are added to this contact when they arrive.
        let key = CallsignLookup.lookupCall(for: call)
        if lookupResult?.call != key, Settings.lookupEnabled {
            awaitingLookup[key, default: []].append(qso.id)
            startLookup(for: call)
        }

        logTable.showAllContacts()
        resetForm()
        focusCallsign()
        registerUndoLog(qso.id, form: typed)
        onLogged?(qso.id)
        // With its serial number, when it has one (a contest), so you
        // needn't look in the details (the author, 17 November 2026).
        let number = qso["stx"].trimmingCharacters(in: .whitespaces)
        let serial = number.isEmpty ? "" : ", number \(number)"
        Speaker.say(.logging, full: "Logged \(Callsign.spoken(qso.call))\(serial). \(logbook.countText) in the log.",
                    brief: number.isEmpty ? "Logged." : "Logged, \(number).", cue: .logged)
    }

    // Empties the form and goes back to Callsign. Edit > Undo brings back
    // what was in it.
    @objc func clearForm(_ sender: Any?) {
        // Correcting a logged contact: leave it as it is in the log.
        if let id = correctingID {
            let call = logbook.index(of: id).map { logbook.contacts[$0].call } ?? ""
            resetForm()
            focusCallsign()
            return Speaker.announce(call.isEmpty ? "New contact." : "\(Callsign.spoken(call)) left as it was.")
        }
        let before = formState()
        logTable.showAllContacts()
        resetForm()
        focusCallsign()
        guard !before.isEmpty else { return Speaker.announce("Cleared.") }
        undoManager?.registerUndo(withTarget: self) { $0.unclear(before) }
        undoManager?.setActionName("Clear Form")
        Speaker.announce(undoManager?.isRedoing == true ? "Cleared again." : "Cleared. Command-Z brings it back.")
    }


    @objc func goToCallsign(_ sender: Any?) {
        focusCallsign()
    }

    // Moves focus to the newest contact in the log (rule 6). VoiceOver
    // reads it, and Escape comes back to Callsign.
    @objc func showLastContact(_ sender: Any?) {
        logTable.showLastContact()
    }

    // Moves focus to the details panel for the selected contact (or the
    // newest, if none is selected). Escape goes back to the log.
    @objc func showDetails(_ sender: Any?) {
        guard logTable.selectNewestIfNone() else {
            Speaker.announce("No contacts logged yet.")
            return
        }
        details.focus()
    }

    // Turns this form's menu commands off while a sheet (such as Edit
    // Contact) is open, so a shortcut like Command-Return in the sheet
    // can't log or clear the form behind it.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        view.window?.attachedSheet == nil
    }

    // MARK: - Helpers

    // A contact's start: when its call was done, if that's this call and
    // within the last 2 hours (a call left in the form overnight isn't a
    // contact's start); otherwise now.
    static let longestContact: TimeInterval = 2 * 60 * 60
    static func startTime(_ started: (call: String, at: Date)?, call: String, now: Date) -> Date {
        guard let started, started.call == call, started.at <= now,
              now.timeIntervalSince(started.at) <= longestContact else { return now }
        return started.at
    }

    func focusCallsign() {
        view.window?.makeFirstResponder(callsignField)
    }

    func resetForm() {
        correctingID = nil
        spotFields = [:]
        spottedPark = nil
        startedAt = nil
        clubNumbers = nil
        filledExchange = nil
        serialSent = nil
        noBandWarnedFor = nil
        dupeWarning = nil
        lookupResult = nil
        lastLookupSpeech = nil
        sayWhenLookedUp = nil
        setLookupLine("")
        callsignField.stringValue = ""
        // Each field back to the profile's starting value (5 for Power on
        // the Portable form, say), or empty.
        let starting = Dictionary(formChoices.map { ($0.adif, $0.startingValue) }, uniquingKeysWith: { a, _ in a })
        for (adif, field) in fieldsByName {
            field.stringValue = starting[adif] ?? ""
        }
        typedRadioFields = []
        fillRadioFields()
        fillSerial()
    }

    private func observeLogbook() {
        let observed = logbook
        logbook.observe { [weak self] in
            guard let self, self.logbook === observed else { return }
            self.updateLogHeading()
        }
    }

    // Switches the form and the log under it to another log (Logs.swift
    // has already checked the form is empty). Everything tied to the old
    // log goes: the undo history (Command-Z must never act on a log you've
    // left), lookups waiting to fill logged contacts, a correction in
    // progress. The views stay, and focus goes to Callsign.
    func use(_ newLogbook: Logbook) {
        logbook = newLogbook
        view.window?.undoManager?.removeAllActions()
        awaitingLookup = [:]
        observeLogbook()
        logTable.use(newLogbook)
        resetForm()
        updateLogHeading()
    }

    // The mode now, for dupes and "needed": as typed on the form, or the
    // radio's. The radio's data modes (PKTUSB, PKTLSB ...) can't be named
    // for the log (FT8? PSK?), but they're data, so "DATA" here, not
    // unknown, which once made every sideband contact look like a dupe.
    func modeNow() -> String {
        if let typed = onForm("mode"), !typed.isEmpty { return typed }
        guard let reading = RadioMonitor.shared.reading else { return "" }
        if let mode = reading.fields["mode"] { return mode }
        return reading.mode.uppercased().hasPrefix("PKT") ? "DATA" : ""
    }

    // A field's text, only if it's on the form now. Fields stay made when
    // the form changes (so typing survives a profile switch), and a hidden
    // one can hold old text: a Mode of CW from the Portable profile made
    // every contact a dupe in a Field Day log, whatever the radio said
    // (the author, 17 November 2026). Nil when the field isn't on the form.
    func onForm(_ adif: String) -> String? {
        guard formChoices.contains(where: { $0.adif == adif }) else { return nil }
        return fieldsByName[adif]?.stringValue.trimmingCharacters(in: .whitespaces)
    }

    // The fill-ins for CW messages (CWMessages.swift): yours from the
    // profile and Settings > CW, theirs from the form, the lookup and
    // club numbers.
    func cwFillIns() -> [String: String] {
        let station = Settings.currentProfile.station
        let call = Callsign.normalized(callsignField.stringValue)
        func theirs(_ adif: String) -> String {
            let typed = onForm(adif) ?? ""
            if !typed.isEmpty { return typed }
            if let clubs = clubNumbers, clubs.call == call, let value = clubs.values[adif] { return value }
            if let result = lookupResult, result.call == CallsignLookup.lookupCall(for: call) {
                // QRZ's name is the full name; CW sends the first.
                if adif == "name" { return result.firstName }
                return result.fields[adif] ?? ""
            }
            return ""
        }
        let rst = onForm("rst_sent") ?? ""
        // Your exchange: as typed in Exchange sent, or its starting value
        // if it's not on the form.
        let sent = onForm("stx_string")
            ?? formChoices.first { $0.adif == "stx_string" }?.startingValue ?? ""
        return ["SENT": sent, "MYCALL": station["station_callsign"] ?? "", "MYNAME": Settings.cwMyName,
                "MYSTATE": station["my_state"] ?? "", "NR": serialForContact(),
                "CALL": call, "NAME": theirs("name"), "STATE": theirs("state"), "SKCC": theirs("skcc"),
                "RST": rst.isEmpty ? "599" : rst]
    }

    // MARK: Serial numbers
    //
    // "Serial sent" (STX) counts itself: when it's on the form, a fresh
    // form shows the next number, 1 more than the highest already logged
    // in this log for the same contest (the form's Contest, or none). So
    // it's right after a deleted contact, a correction, or contacts pasted
    // in, and each log and contest has its own count. Type over it to
    // change it; logging moves on from whatever was logged. {NR} in a CW
    // message sends the same number, and is logged as Serial sent even
    // when the field isn't on the form. (the author, 17 November 2026: contests
    // need serials with or without the keyer.)

    // The contest the form is for: its Contest field, or that field's
    // starting value if it isn't on the form.
    private var formContest: String {
        let typed = onForm("contest_id")
            ?? formChoices.first { $0.adif == "contest_id" }?.startingValue ?? ""
        return typed.trimmingCharacters(in: .whitespaces).uppercased()
    }

    func nextSerial() -> Int {
        Contest.nextSerial(in: logbook.contacts, contest: formContest)
    }

    // Puts the next number in Serial sent, if it's on the form.
    private func fillSerial() {
        guard formChoices.contains(where: { $0.adif == "stx" }), let field = fieldsByName["stx"] else { return }
        field.stringValue = String(nextSerial())
    }

    // This contact's serial: as shown (or typed) in Serial sent, or the
    // next one.
    func serialForContact() -> String {
        let shown = onForm("stx") ?? ""
        return shown.isEmpty ? String(nextSerial()) : shown
    }

    // A CW message sent {NR}: that number is logged with the contact, as
    // its Serial sent, even if the field isn't on the form.
    private var serialSent: String?
    func serialWasSent(_ serial: String) { serialSent = serial }

    // MARK: - Building the form

    // The form's Tab stops in order: Callsign, then each field marked as a
    // Tab stop.
    private var tabStops: [NSTextField] {
        [callsignField] + formChoices.filter(\.tabStop).map { field(for: $0.adif) }
    }

    // A grid with labels on the left and fields on the right, from the
    // choices in Settings. The labels are hidden from VoiceOver (see
    // FieldLabel.swift), because each field speaks its own name.
    private func makeFormGrid() -> NSGridView {
        formChoices = Settings.formFields.filter { LogField.named($0.adif)?.canGoOnForm == true }
        var rows: [[NSView]] = [[FieldLabel("Callsign"), callsignField]]
        formLabels = formChoices.map { LogField.named($0.adif)?.label ?? $0.adif }
        for (choice, label) in zip(formChoices, formLabels) {
            let field = field(for: choice.adif)
            field.setAccessibilityLabel(label)
            rows.append([FieldLabel(label), field])
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.setContentHuggingPriority(.required, for: .vertical)
        formGrid = grid
        linkTabOrder()
        return grid
    }

    // The Tab order, set explicitly rather than left to macOS, so it never
    // changes by accident. Tab goes from each Tab stop to the next, wrapping
    // to Callsign. A field that isn't a Tab stop (if you click in it or
    // reach it with VoiceOver) moves on to the next Tab stop after it.
    private func linkTabOrder() {
        let stops = tabStops
        let all = [callsignField] + formChoices.map { field(for: $0.adif) }
        for (index, field) in all.enumerated() {
            let next = all[(index + 1)...].first { stops.contains($0) } ?? callsignField
            field.nextKeyView = next
        }
    }

    // Shift-Tab: the Tab stop before this field, wrapping from Callsign to
    // the last. Done here rather than by macOS, which works Shift-Tab out
    // from nextKeyView: when a skipped field (Name) and Callsign both lead
    // to RST sent, macOS can pick Name, and Shift-Tab lands on a field
    // that isn't a Tab stop.
    func previousTabStop(before field: NSTextField) -> NSTextField {
        let stops = tabStops
        let all = [callsignField] + formChoices.map { self.field(for: $0.adif) }
        guard let index = all.firstIndex(of: field) else { return callsignField }
        return all[..<index].last { stops.contains($0) } ?? stops.last ?? callsignField
    }

    // Swaps in a new grid if the form's fields changed in Settings. Text
    // already typed stays in its field; focus stays where it was.
    private func rebuildFormIfChanged() {
        let choices = Settings.formFields.filter { LogField.named($0.adif)?.canGoOnForm == true }
        guard choices != formChoices || choices.map({ LogField.named($0.adif)?.label ?? $0.adif }) != formLabels,
              let stack = mainStack, let index = stack.arrangedSubviews.firstIndex(of: formGrid) else { return }
        // The form field you're in, if any. While you type in a field,
        // macOS's first responder is a shared "field editor" standing in
        // for it, not the field itself, so ask the editor whose it is.
        // (Restoring the field editor itself fails once its field has been
        // moved, and leaves focus nowhere.)
        let responder = view.window?.firstResponder
        let focusedField = ((responder as? NSText)?.delegate as? NSTextField) ?? (responder as? NSTextField)
        let wasInForm = focusedField.map { $0 === callsignField || fieldsByName.values.contains($0) } ?? false
        let wasOnForm = Set(formChoices.map(\.adif))
        let old = formGrid
        // Take the fields out of the old grid before putting them in the new.
        for field in [callsignField] + Array(fieldsByName.values) { field.removeFromSuperview() }
        stack.removeArrangedSubview(old)
        old.removeFromSuperview()
        stack.insertArrangedSubview(makeFormGrid(), at: index)
        // Fields new to the form (after switching profiles, say) start at
        // their starting values; fields already there keep what's typed.
        // (While correcting a contact, they get its values instead, so
        // saving doesn't overwrite them.)
        let corrected = correctingID.flatMap { logbook.index(of: $0) }.map { logbook.contacts[$0] }
        for choice in formChoices where !wasOnForm.contains(choice.adif) {
            field(for: choice.adif).stringValue = corrected?[choice.adif] ?? choice.startingValue
        }
        // Serial sent just added (another profile, say): the next number.
        if corrected == nil, !wasOnForm.contains("stx") { fillSerial() }
        stack.setCustomSpacing(20, after: stack.arrangedSubviews[index - 1])
        // New radio fields get the radio's values.
        fillRadioFields()
        // Back to the field you were in; or, if it's no longer on the form,
        // to Callsign. Focus elsewhere (the log, Settings) is left alone.
        if wasInForm, let focusedField {
            view.window?.makeFirstResponder(focusedField.window == nil ? callsignField : focusedField)
        }
    }
}
