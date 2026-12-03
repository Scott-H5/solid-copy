// Updates.swift
//
// Solid Copy updating itself, with Sparkle (sparkle-project.org; MIT
// licence, docs/CREDITS.md), so testers and users needn't fetch each new
// version from GitHub (the author, 3 December 2026).
//
// How it works:
//   - Each release on GitHub carries appcast.xml, a small feed naming the
//     newest version and its download (release.sh makes it). Info.plist's
//     SUFeedURL points at the latest release's copy.
//   - Solid Copy reads the feed once a day if you let it (Sparkle asks on
//     the second launch; Solid Copy > Check for Updates Automatically
//     changes it), or when you choose Solid Copy > Check for Updates….
//   - A newer version is offered in Sparkle's own window, with its release
//     notes; Install downloads it, checks it, replaces Solid Copy and
//     opens it again.
//   - The download must carry a signature made with the author's private
//     key (kept in the Keychain), which Info.plist's SUPublicEDKey
//     checks, and it's checked before it's even unpacked
//     (SUVerifyUpdateBeforeExtraction). Sparkle also checks it's signed by
//     the same Apple developer as the copy it replaces. So a download that
//     isn't the author's is refused, even if the feed were tampered with.
//   - Solid Copy is sandboxed, so it can't replace itself: Sparkle's own
//     helper does the install (SUEnableInstallerLauncherService, and the
//     two entitlements that let Solid Copy reach it).
//
// For trying an update before it's published: a feed address given when
// Solid Copy is opened is used instead of the real one, for that launch
// only (Solid Copy is sandboxed, so `defaults write` from Terminal can't
// reach its settings; a launch option can):
//   open -a "Solid Copy" --args -updates.testFeed http://127.0.0.1:8765/appcast.xml
// The signature checks still apply, so only an update signed with the
// author's key installs.

import AppKit
import Sparkle

@MainActor
final class Updates: NSObject, SPUUpdaterDelegate, NSMenuItemValidation {
    static let shared = Updates()
    static let testFeedKey = "updates.testFeed"

    // Sparkle's standard controller: its windows, and the daily check.
    // Started at launch (start), not on creation, so a problem starting it
    // is said in words rather than in Sparkle's own alert at an odd moment.
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)

    func start() {
        do {
            try controller.updater.start()
        } catch {
            // Updates can't run (a damaged copy, say); Solid Copy works on
            // without them, and Activity says why.
            Activity.shared.record("Updates", "Updates", ok: false,
                                   latest: "Checking for updates isn't available: \(error.localizedDescription)")
        }
    }

    // Solid Copy > Check for Updates…: now, with Sparkle's window saying
    // what it found (a newer version, or "You're up to date").
    @objc func checkForUpdates(_ sender: Any?) {
        controller.checkForUpdates(sender)
    }

    // Solid Copy > Check for Updates Automatically: once a day, or not.
    @objc func toggleAutomaticChecks(_ sender: Any?) {
        let updater = controller.updater
        updater.automaticallyChecksForUpdates.toggle()
        Speaker.announce(updater.automaticallyChecksForUpdates
            ? "Solid Copy checks for updates once a day."
            : "Solid Copy doesn't check for updates by itself. Check for Updates in the Solid Copy menu checks now.")
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(checkForUpdates(_:)):
            return controller.updater.canCheckForUpdates
        case #selector(toggleAutomaticChecks(_:)):
            item.state = controller.updater.automaticallyChecksForUpdates ? .on : .off
            return true
        default:
            return true
        }
    }

    // The feed: a test one if set (see the top of this file), otherwise
    // Info.plist's.
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        let test = UserDefaults.standard.string(forKey: Self.testFeedKey) ?? ""
        return test.isEmpty ? nil : test
    }
}
