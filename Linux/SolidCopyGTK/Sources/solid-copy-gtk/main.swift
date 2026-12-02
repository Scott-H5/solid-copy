// main.swift
//
// The Linux app's first logging screen. It has the fields for one contact
// (callsign, time, frequency, mode, reports, name, notes) and a Log button
// that saves the contact to the shared log file. Each field has a name that
// a screen reader (Orca) can speak, and a status line says what happened.

import Foundation
import Gtk
import CGtk
import SolidCopyCore

// Sets the name a screen reader (Orca) speaks for a widget. Without a name,
// Orca may read nothing, so every field and button sets one.
func setAccessibleName(_ widget: UnsafeMutableRawPointer, _ name: String) {
    let accessible = widget.assumingMemoryBound(to: GtkAccessible.self)
    var property = GTK_ACCESSIBLE_PROPERTY_LABEL
    var value = GValue()
    g_value_init(&value, g_type_from_name("gchararray"))
    g_value_set_string(&value, name)
    gtk_accessible_update_property_value(accessible, 1, &property, &value)
    g_value_unset(&value)
}

// Tells the screen reader this widget has no popup. GTK can mark text fields
// as having one, and Orca then says "popup" without a way to open it.
func setNoPopup(_ widget: UnsafeMutableRawPointer) {
    let accessible = widget.assumingMemoryBound(to: GtkAccessible.self)
    var property = GTK_ACCESSIBLE_PROPERTY_HAS_POPUP
    var value = GValue()
    g_value_init(&value, g_type_from_name("gboolean"))
    g_value_set_boolean(&value, 0)
    gtk_accessible_update_property_value(accessible, 1, &property, &value)
    g_value_unset(&value)
}

// The text in a text field, trimmed of spaces.
func entryText(_ entry: UnsafeMutablePointer<GtkWidget>) -> String {
    let editable = UnsafeMutableRawPointer(entry).assumingMemoryBound(to: GtkEditable.self)
    guard let raw = gtk_editable_get_text(editable) else { return "" }
    return String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines)
}

// Puts text in a text field.
func setEntryText(_ entry: UnsafeMutablePointer<GtkWidget>, _ text: String) {
    let editable = UnsafeMutableRawPointer(entry).assumingMemoryBound(to: GtkEditable.self)
    gtk_editable_set_text(editable, text)
}

// The log file: one folder in the user's home, shared with the Mac app's format.
let logFolder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/share/solid-copy")
let logFile = logFolder.appendingPathComponent("log.sqlite")

// Times are typed and shown in UTC, as ADIF requires: 2026-12-01 14:30.
let utcFormat: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.locale = Locale(identifier: "en_US_POSIX")
    return formatter
}()

// Globals, because the C button callback can't capture local variables.
var logDatabase: LogDatabase?
var fieldEntries: [String: UnsafeMutablePointer<GtkWidget>] = [:]
var statusLabel: UnsafeMutablePointer<GtkWidget>?
var applicationWidget: UnsafeMutableRawPointer?

func setStatus(_ message: String) {
    guard let statusLabel else { return }
    let label = UnsafeMutableRawPointer(statusLabel).assumingMemoryBound(to: GtkLabel.self)
    gtk_label_set_text(label, message)
}

// Saves the contact on the form. Says what went wrong if it can't.
func saveContact() {
    let call = entryText(fieldEntries["Callsign"]!).uppercased()
    guard !call.isEmpty else { setStatus("Enter a callsign first."); return }

    let timeText = entryText(fieldEntries["Date and time (UTC)"]!)
    var timeOn = Date()
    if !timeText.isEmpty {
        guard let parsed = utcFormat.date(from: timeText) else {
            setStatus("The time must look like 2026-12-01 14:30 (UTC).")
            return
        }
        timeOn = parsed
    }

    guard let database = logDatabase else { setStatus("The log isn't open."); return }
    let qso = QSO(
        call: call,
        timeOn: timeOn,
        rstSent: entryText(fieldEntries["RST sent"]!),
        rstReceived: entryText(fieldEntries["RST received"]!),
        notes: entryText(fieldEntries["Notes"]!),
        fields: [
            "freq": entryText(fieldEntries["Frequency (MHz)"]!),
            "mode": entryText(fieldEntries["Mode"]!).uppercased(),
            "name": entryText(fieldEntries["Name"]!),
        ])
    do {
        try database.insert(qso)
        setStatus("Saved \(call).")
        // Clear the per-contact fields, but keep the time and frequency,
        // since the next contact often has the same ones.
        for key in ["Callsign", "RST sent", "RST received", "Name", "Notes"] {
            setEntryText(fieldEntries[key]!, "")
        }
        setEntryText(fieldEntries["Date and time (UTC)"]!, utcFormat.string(from: Date()))
    } catch {
        setStatus("Couldn't save: \(error.localizedDescription)")
    }
}

// Adds one row: its label on the left, its text field on the right.
func addRow(_ grid: UnsafeMutablePointer<GtkGrid>, row: Int32, title: String, initial: String = "") {
    let label = gtk_label_new(title)!
    gtk_grid_attach(grid, label, 0, row, 1, 1)
    let entry = gtk_entry_new()!
    gtk_grid_attach(grid, entry, 1, row, 1, 1)
    setEntryText(entry, initial)
    setAccessibleName(UnsafeMutableRawPointer(entry), title)
    setNoPopup(UnsafeMutableRawPointer(entry))
    fieldEntries[title] = entry
}

Application.run(id: "org.solidcopy.app", activationHandler: { app in
    let application = app.ptr.assumingMemoryBound(to: GtkApplication.self)
    applicationWidget = UnsafeMutableRawPointer(application)

    // Open the log, creating its folder the first time.
    do {
        try FileManager.default.createDirectory(at: logFolder, withIntermediateDirectories: true)
        logDatabase = try LogDatabase(fileURL: logFile)
    } catch {
        print("Couldn't open the log: \(error.localizedDescription)")
    }

    // GTK hands back a widget pointer; a window is a widget, so re-type it.
    let widget = gtk_application_window_new(application)!
    let window = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GtkWindow.self)
    gtk_window_set_title(window, "Solid Copy: log a contact")
    gtk_window_set_default_size(window, 520, 420)
    setAccessibleName(UnsafeMutableRawPointer(widget), "Solid Copy: log a contact")

    let grid = gtk_grid_new()!
    let gridTyped = UnsafeMutableRawPointer(grid).assumingMemoryBound(to: GtkGrid.self)
    gtk_grid_set_row_spacing(gridTyped, 8)
    gtk_grid_set_column_spacing(gridTyped, 12)
    gtk_widget_set_margin_top(grid, 16)
    gtk_widget_set_margin_bottom(grid, 16)
    gtk_widget_set_margin_start(grid, 16)
    gtk_widget_set_margin_end(grid, 16)

    let nowText = utcFormat.string(from: Date())
    addRow(gridTyped, row: 0, title: "Callsign")
    addRow(gridTyped, row: 1, title: "Date and time (UTC)", initial: nowText)
    addRow(gridTyped, row: 2, title: "Frequency (MHz)")
    addRow(gridTyped, row: 3, title: "Mode")
    addRow(gridTyped, row: 4, title: "RST sent")
    addRow(gridTyped, row: 5, title: "RST received")
    addRow(gridTyped, row: 6, title: "Name")
    addRow(gridTyped, row: 7, title: "Notes")

    // The Log button saves the contact on the form.
    let logButton = gtk_button_new_with_label("Log contact")!
    gtk_grid_attach(gridTyped, logButton, 0, 8, 2, 1)
    let onLog: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, _ in
        saveContact()
    }
    g_signal_connect_data(
        UnsafeMutableRawPointer(logButton), "clicked",
        unsafeBitCast(onLog, to: GCallback.self),
        nil, nil, GConnectFlags(rawValue: 0))

    // The status line says whether the last Log press worked.
    statusLabel = gtk_label_new("Ready.")!
    gtk_grid_attach(gridTyped, statusLabel!, 0, 9, 2, 1)

    gtk_window_set_child(window, grid)
    gtk_window_present(window)

    // Ctrl+Q quits the app, as on most Linux programs. The action is named
    // "quit" in the app's own action list, and the key is bound to it.
    let quitAction = g_simple_action_new("quit", nil)!
    g_action_map_add_action(
        UnsafeMutableRawPointer(application).assumingMemoryBound(to: GActionMap.self),
        UnsafeMutableRawPointer(quitAction).assumingMemoryBound(to: GAction.self))
    let onQuit: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, _, _ in
        g_application_quit(UnsafeMutableRawPointer(applicationWidget!).assumingMemoryBound(to: GApplication.self))
    }
    g_signal_connect_data(
        UnsafeMutableRawPointer(quitAction), "activate",
        unsafeBitCast(onQuit, to: GCallback.self),
        nil, nil, GConnectFlags(rawValue: 0))
    let quitKeys: [UnsafePointer<CChar>?] = [UnsafePointer(strdup("<Control>q")), nil]
    quitKeys.withUnsafeBufferPointer { keys in
        gtk_application_set_accels_for_action(application, "app.quit", keys.baseAddress)
    }
})
