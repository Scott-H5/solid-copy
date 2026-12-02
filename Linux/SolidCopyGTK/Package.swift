// swift-tools-version:5.9
// Package.swift
//
// The Linux (Ubuntu, GNOME) app. It's a separate package so the Mac build
// doesn't need GTK. It uses the shared core in the repo root (log, ADIF,
// contests and the rest) and SwiftGtk, a Swift binding for GTK 4 (BSD-2-Clause,
// see docs/CREDITS.md). Build on Ubuntu with the packages listed in
// Linux/SolidCopyGTK/README.md.

import PackageDescription

let package = Package(
    name: "SolidCopyGTK",
    dependencies: [
        .package(path: "../.."),
        .package(url: "https://github.com/rhx/SwiftGtk.git", branch: "gtk4"),
    ],
    targets: [
        .executableTarget(
            name: "solid-copy-gtk",
            dependencies: [
                .product(name: "SolidCopyCore", package: "solid-copy"),
                .product(name: "Gtk", package: "SwiftGtk"),
            ]
        ),
    ]
)
