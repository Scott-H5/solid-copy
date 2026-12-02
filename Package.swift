// swift-tools-version:5.9
// Package.swift
//
// The portable core of Solid Copy: the log, ADIF, contests, awards, band
// plans, lookups, uploads and the radio's own commands. It builds with
// Swift on the Mac and on Linux (Ubuntu), with no Apple windows.
//
// The Mac app still builds from project.yml with Xcode. A file joins this
// list only when it no longer needs Apple-only parts (AppKit, Network,
// CryptoKit, Darwin sockets). Build notes: Linux/SolidCopyGTK/README.md.

import PackageDescription

let package = Package(
    name: "SolidCopyCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SolidCopyCore", targets: ["SolidCopyCore"]),
    ],
    targets: [
        // Linux only: the system's SQLite, through Linux/CSQLite (apt: libsqlite3-dev).
        .systemLibrary(name: "CSQLite", path: "Linux/CSQLite"),
        .target(
            name: "SolidCopyCore",
            dependencies: [
                .target(name: "CSQLite", condition: .when(platforms: [.linux])),
            ],
            path: "Sources",
            sources: [
                "Activity/Activity.swift",
                "Awards/Awards.swift",
                "Awards/ClubAwards.swift",
                "BandPlan/BandPlan.swift",
                "BandPlan/BandPlanUS.swift",
                "Conditions/BandConditions.swift",
                "Export/LogExport.swift",
                "Import/ADIFImport.swift",
                "Import/ADXImport.swift",
                "Import/LogImport.swift",
                "Import/SQLLogImport.swift",
                "LoTW/LoTW.swift",
                "Lookup/CallookClient.swift",
                "Lookup/CallsignLookup.swift",
                "Lookup/ClubLists.swift",
                "Lookup/ClubNumbers.swift",
                "Lookup/Countries.swift",
                "Lookup/LookupResult.swift",
                "Lookup/ParkList.swift",
                "Lookup/QRZClient.swift",
                "Lookup/SKCCRoster.swift",
                "Model/ADIFLocation.swift",
                "Model/BackupCopy.swift",
                "Model/Callsign.swift",
                "Model/CWMessages.swift",
                "Model/Contest.swift",
                "Model/Database.swift",
                "Model/GreatCircle.swift",
                "Model/LogDatabase.swift",
                "Model/LogField.swift",
                "Model/LogList.swift",
                "Model/Logbook.swift",
                "Model/QSL.swift",
                "Model/QSO.swift",
                "Model/SHA256.swift",
                "Model/Upload.swift",
                "Net/TCPLink.swift",
                "Radio/KenwoodCAT.swift",
                "Radio/RadioEntry.swift",
                "Radio/RadioLink.swift",
                "Radio/RadioReading.swift",
                "Radio/RadioSettings.swift",
                "Settings/Keychain.swift",
                "Settings/Settings.swift",
                "Spots/DXCluster.swift",
                "Spots/RefreshPacer.swift",
                "Spots/Spots.swift",
                "Spots/WorkedCountries.swift",
                "Uploads/ClubLogUpload.swift",
                "Uploads/EQSLUpload.swift",
                "Uploads/OneByOneUpload.swift",
                "Uploads/QRZLogbook.swift",
                "Uploads/QRZLogbookSync.swift",
                "Uploads/QRZLogbookUpload.swift",
                "WSJTX/WSJTXLogging.swift",
                "WSJTX/WSJTXMessage.swift",
            ]
        ),
    ]
)
