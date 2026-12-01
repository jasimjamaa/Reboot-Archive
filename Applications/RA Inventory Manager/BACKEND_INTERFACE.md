# Reboot Archive inventory backend interface

`inventory_api.py` is the stable boundary used by the macOS app. It reads one
JSON request per input line and writes exactly one JSON response line. It never
opens prompts or file pickers.

```json
{"requestId":"a1","operation":"dashboard","repository":"/path/to/Reboot-Archive","payload":{}}
```

Successful responses use `{"requestId":"a1","ok":true,"data":{…}}`.
Failures use `{"requestId":"a1","ok":false,"error":{"message":"…"}}`.

Supported operations: `validateRepository`, `listInventory`, `getListing`,
`nextProductId`, `createListing`, `updateListing`, `setVisibility`,
`archiveListing`, `addMedia`, `regenerate`, `dashboard`, `audit`, `export`, and
`backups`, and `restoreBackup`. Restore requires the full path returned by the
`backups` operation and first creates a new safety backup. Their payload field names are defined directly in
`inventory_api.py`; this intentionally keeps the Swift application independent
of Python objects and console output.

The development app launches the bundled interface through `/usr/bin/env
python3` per request, with a 30-second deadline. For distribution, ship a
Python 3.11 standalone executable (for example a PyInstaller build) plus
`inventory_api.py`, `inventory_backend.py`, and its standard-library
dependencies in the app's Resources directory. Update the Swift backend client
to resolve that executable from `Bundle.main`; no permanent local server is
required.
