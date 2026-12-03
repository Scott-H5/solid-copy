// LogEntryViewController+Search.swift
//
// The log's heading (how many contacts, and what it's showing), Search
// the Log (Command-F) and Find This Call in the Log (Option-Command-F).
// They narrow the log under the form; the log itself is
// LogTableViewController.

import AppKit

extension LogEntryViewController {

    func updateLogHeading() {
        if let text = logTable.searchFilter {
            let count = shownCount
            logHeading.stringValue = "Log: \(Self.matchText(count)) “\(text)”. Escape shows the whole log."
        } else if let which = logTable.qslFilter {
            let count = shownCount
            logHeading.stringValue = "Log: \(count == 1 ? "1 contact" : "\(count) contacts") \(which.heading). "
                + "Escape shows the whole log."
        } else if let call = logTable.callFilter {
            let count = logbook.contacts.filter { $0.call == call }.count
            logHeading.stringValue = "Log: \(count == 1 ? "1 contact" : "\(count) contacts") with \(call). "
                + "Escape shows the whole log."
        } else {
            logHeading.stringValue = "Log: \(logbook.countText)"
        }
    }

    // How many contacts the log is showing.
    private var shownCount: Int {
        logTable.shownRows
    }

    // "No contacts match", "1 contact matches", "12 contacts match".
    private static func matchText(_ count: Int) -> String {
        switch count {
        case 0: return "No contacts match"
        case 1: return "1 contact matches"
        default: return "\(count) contacts match"
        }
    }

    // Contact > Search the Log (Command-F): puts focus in the search field,
    // with any earlier search selected so typing replaces it.
    @objc func searchLog(_ sender: Any?) {
        view.window?.makeFirstResponder(searchField)
        searchField.currentEditor()?.selectAll(nil)
    }

    // Runs the search after a short pause in typing (so a fast typist
    // doesn't search a big log once per letter), then says how many match
    // after a longer pause.
    func searchChanged() {
        searchAnnouncement?.cancel()
        let text = searchField.stringValue
        searchAnnouncement = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self, !Task.isCancelled else { return }
            let count = self.logTable.search(text)
            self.updateLogHeading()
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled else { return }
            Speaker.announce(Self.matchText(count) + ".")
        }
    }

    // Keys in the search field: Return, Down Arrow or Tab go to the first
    // match; Escape clears the search and goes back to Callsign.
    func searchKey(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:)),
             #selector(NSResponder.insertTab(_:)):
            // Search now, in case the pause hasn't passed yet.
            searchAnnouncement?.cancel()
            logTable.search(searchField.stringValue)
            updateLogHeading()
            if shownCount == 0 {
                Speaker.announce(Self.matchText(0) + ".")
            } else {
                searchAnnouncement?.cancel()
                logTable.focusFirstContact()
            }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            searchAnnouncement?.cancel()
            searchField.stringValue = ""
            logTable.showAllContacts()
            focusCallsign()
            return true
        default:
            return false
        }
    }

    // A reminder on the lookup line when there are earlier contacts.
    func findHint(for call: String) -> String {
        logbook.contacts.contains { $0.call == call } ? " Option-Command-F shows them." : ""
    }

    // Contact > Find This Call in the Log (Option-Command-F): narrows the log to
    // the call in the Callsign field (or, from the log, the selected
    // contact's call) and moves focus to the newest of them. Tab goes to
    // its details (notes and all); Escape shows the whole log again and
    // comes back to Callsign, with the form as you left it.
    @objc func findCallInLog(_ sender: Any?) {
        // In the log or details: the selected contact's call. Anywhere
        // else: the call in the Callsign field.
        let inLog = view.window?.firstResponder is LogTableView || view.window?.firstResponder is DetailsTableView
        let call = inLog ? (logTable.selectedContact?.call ?? "") : Callsign.normalized(callsignField.stringValue)
        guard !call.isEmpty else {
            Speaker.announce("Type a callsign first.")
            return
        }
        let count = logTable.showContacts(with: call)
        if count == 0 {
            Speaker.announce("No contacts with \(Callsign.spoken(call)) in the log.")
        } else {
            Speaker.announce("\(count == 1 ? "1 contact" : "\(count) contacts") with \(Callsign.spoken(call)).")
        }
    }
}
