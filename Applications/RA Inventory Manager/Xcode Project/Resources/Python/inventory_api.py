#!/usr/bin/env python3
"""JSON-lines command adapter for Reboot Archive Inventory.

Request: {"requestId":"…","operation":"dashboard","repository":"/path","payload":{}}
Response: {"requestId":"…","ok":true,"data":{…}} or a structured error.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

from inventory_backend import InventoryBackend, InventoryError


def dispatch(request: dict[str, Any]) -> dict[str, Any]:
    request_id = request.get("requestId")
    try:
        repository = request.get("repository")
        if not isinstance(repository, str):
            raise InventoryError("repository must be a path string.")
        operation = request.get("operation")
        payload = request.get("payload") or {}
        if not isinstance(payload, dict):
            raise InventoryError("payload must be an object.")
        backend = InventoryBackend(Path(repository))
        operations = {
            "validateRepository": lambda: backend.validate_repository(),
            "listInventory": lambda: backend.list_inventory(payload.get("includeArchived", True)),
            "getListing": lambda: backend.get_listing(str(payload["productId"])),
            "nextProductId": backend.next_product_id,
            "createListing": lambda: backend.create_listing(payload.get("listing", {})),
            "updateListing": lambda: backend.update_listing(str(payload["productId"]), payload.get("changes", {})),
            "setVisibility": lambda: backend.set_visibility(str(payload["productId"]), bool(payload["active"])),
            "archiveListing": lambda: backend.archive_listing(str(payload["productId"]), str(payload["soldDate"]), payload.get("salePrice")),
            "unarchiveListing": lambda: backend.unarchive_listing(str(payload["productId"])),
            "addMedia": lambda: backend.add_media(str(payload["productId"]), payload.get("cover"), payload.get("images", []), payload.get("report")),
            "removeMedia": lambda: backend.remove_media(str(payload["productId"]), str(payload["filename"])),
            "reorderMedia": lambda: backend.reorder_media(str(payload["productId"]), payload.get("images", [])),
            "regenerate": lambda: backend.regenerate(payload.get("productId")),
            "dashboard": backend.dashboard,
            "audit": backend.audit,
            "export": backend.export_inventory,
            "backups": backend.backups,
            "restoreBackup": lambda: backend.restore_backup(str(payload["backupPath"])),
        }
        if operation not in operations:
            raise InventoryError(f"Unsupported operation: {operation}")
        return {"requestId": request_id, "ok": True, "data": operations[operation]()}
    except (InventoryError, KeyError, OSError, ValueError, TypeError) as error:
        return {"requestId": request_id, "ok": False, "error": {"message": str(error)}}


def main() -> int:
    for line in sys.stdin:
        try:
            request = json.loads(line)
            if not isinstance(request, dict):
                raise ValueError("Request must be a JSON object.")
            response = dispatch(request)
        except (json.JSONDecodeError, ValueError) as error:
            response = {"requestId": None, "ok": False, "error": {"message": str(error)}}
        print(json.dumps(response, ensure_ascii=False), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
