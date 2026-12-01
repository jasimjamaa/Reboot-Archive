# Reboot Archive

Reboot Archive is a curated archive and resale platform for vintage Apple technology. The repository contains the static website, the shared inventory data it publishes, and the native tools used to manage it.

## Repository structure

```text
.
├── README.md
├── AGENTS.md
├── Applications/
│   ├── RA Inventory Manager/
│   │   ├── Xcode Project/          # macOS SwiftUI app and bundled Python backend
│   │   │   └── Resources/Python/   # inventory_manager.py and backend modules
│   │   ├── BACKEND_INTERFACE.md
│   │   └── pyproject.toml
│   ├── Pocket Archive/
│   │   └── Xcode Project/          # iOS SwiftUI project
│   └── Releases/                   # local .app and .ipa exports (ignored by Git)
├── Website/
│   ├── Assets/
│   │   ├── CSS/
│   │   └── JavaScript/
│   ├── collections.html
│   ├── archive.html
│   └── *.html                      # remaining static pages and shared web assets
└── inventory/
    ├── catalog.json                # generated catalogue summary
    ├── sequence.json               # next Reboot Archive product number
    └── RA0001/                     # one listing's data, media, and generated page
```

`Website/` and `inventory/` are deliberately separate from the applications. The apps manage the data and publish the static site, but neither website nor inventory data is compiled into an application bundle.

## Website and inventory

The website is static HTML, CSS, and JavaScript, suitable for static hosting. Current collection and sold archive cards are generated from `inventory/<product-id>/listing.json`. Each listing folder contains its source record, plain-text description, media, optional condition report, and generated `listing.html`.

The protected inventory regions in `Website/collections.html` and `Website/archive.html` must retain their marker comments. They allow the publisher to update only listing grids.

## RA Inventory Manager (macOS)

`Applications/RA Inventory Manager/Xcode Project/` is the native macOS SwiftUI project. Its Python publisher and API modules live in `Resources/Python/` and are copied into the app bundle by the Xcode target. The app executes that bundled backend against the repository selected in Settings; it expects the `Website/` and `inventory/` folders at the repository root.

Open `RebootArchiveInventory.xcodeproj` in Xcode and choose a macOS destination. For Swift Package development, run:

```bash
swift run --package-path "Applications/RA Inventory Manager/Xcode Project"
```

The backend requires a working `python3` command on the Mac. Its protocol is documented in [BACKEND_INTERFACE.md](Applications/RA%20Inventory%20Manager/BACKEND_INTERFACE.md).

## Pocket Archive (iOS)

`Applications/Pocket Archive/Xcode Project/` contains the Pocket Archive iOS SwiftUI project. It is independent of the website and inventory publisher. Build and archive it in Xcode, then place a local `.ipa` export in `Applications/Releases/` when needed; release artifacts are ignored by Git.

## Formatting and checks

Website tooling is in `Website/package.json`. Python formatting configuration is in `Applications/RA Inventory Manager/pyproject.toml`.

```bash
cd Website && npm install && npm run format:check
python3 -m ruff check "Applications/RA Inventory Manager/Xcode Project/Resources/Python"
```

The `.gitignore` excludes editor state, build products, dependency caches, local inventory backups, and release exports, while retaining source projects, inventory records, and website sources.
