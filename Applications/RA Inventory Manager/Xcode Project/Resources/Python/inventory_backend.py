"""Non-interactive inventory service used by the CLI and the macOS application.

The on-disk listing format intentionally remains the established Reboot Archive
format.  Public methods return JSON-safe dictionaries and raise ``InventoryError``
with an actionable message; neither interface relies on terminal prompts.
"""

from __future__ import annotations

import shutil
from datetime import date
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

import inventory_manager as publisher


class InventoryError(ValueError):
    """A request cannot be completed without risking inventory integrity."""


REQUIRED_FIELDS = ("Title", "Device Model", "Condition")
MEDIA_EXTENSIONS = {".avif", ".heic", ".jpeg", ".jpg", ".png", ".tif", ".tiff", ".webp"}


class InventoryBackend:
    """Repository-scoped service for inventory records and static-site publishing."""

    def __init__(self, repository: str | Path):
        self.repository = Path(repository).expanduser().resolve()
        self._configure_publisher()
        self.validate_repository()

    def _configure_publisher(self) -> None:
        publisher.ROOT = self.repository
        publisher.INVENTORY = self.repository / "inventory"
        publisher.CATALOG = publisher.INVENTORY / "catalog.json"
        publisher.SEQUENCE = publisher.INVENTORY / "sequence.json"
        publisher.WEBSITE = self.repository / "Website"
        publisher.COLLECTIONS = publisher.WEBSITE / "collections.html"
        publisher.ARCHIVE = publisher.WEBSITE / "archive.html"

    def validate_repository(self) -> dict[str, Any]:
        missing = [
            name
            for name, path in {
                "inventory": self.repository / "inventory",
                "Website/collections.html": self.repository / "Website/collections.html",
                "Website/archive.html": self.repository / "Website/archive.html",
            }.items()
            if not path.exists()
        ]
        if missing:
            raise InventoryError(
                f"This folder is not a Reboot Archive repository; missing: {', '.join(missing)}."
            )
        for name, markers in {
            "Website/collections.html": ("<!-- INVENTORY:START -->", "<!-- INVENTORY:END -->"),
            "Website/archive.html": ("<!-- ARCHIVE:START -->", "<!-- ARCHIVE:END -->"),
        }.items():
            contents = (self.repository / name).read_text(encoding="utf-8")
            if not all(marker in contents for marker in markers):
                raise InventoryError(f"{name} is missing its protected inventory markers.")
        return {"repository": str(self.repository), "valid": True}

    @staticmethod
    def _copy_file(source: str | Path, destination: Path, allowed: set[str]) -> str:
        source_path = Path(source).expanduser().resolve()
        if not source_path.is_file():
            raise InventoryError(f"Selected file does not exist: {source_path}")
        if source_path.suffix.lower() not in allowed:
            raise InventoryError(f"Unsupported file type: {source_path.suffix or 'no extension'}")
        if destination.exists() and source_path != destination.resolve():
            raise InventoryError(f"Refusing to overwrite existing media: {destination.name}")
        if source_path != destination.resolve():
            shutil.copy2(source_path, destination)
        return destination.name

    @staticmethod
    def _normalise_price(value: Any) -> float | None:
        if value in (None, ""):
            return None
        try:
            amount = Decimal(str(value).replace("£", "").replace(",", ""))
        except InvalidOperation as error:
            raise InventoryError("Price must be a non-negative GBP amount.") from error
        if amount < 0:
            raise InventoryError("Price must be a non-negative GBP amount.")
        return float(amount.quantize(Decimal("0.01")))

    def _listing_path(self, product_id: str) -> Path:
        if not publisher.ID_RE.fullmatch(product_id):
            raise InventoryError("Product ID must use the form RA0001.")
        folder = publisher.INVENTORY / product_id
        if not folder.is_dir():
            raise InventoryError(f"Listing not found: {product_id}")
        return folder

    def _read_listing(self, product_id: str) -> dict[str, Any]:
        folder = self._listing_path(product_id)
        data = publisher.read_json(folder / "listing.json")
        if not isinstance(data, dict):
            raise InventoryError(f"{product_id} has malformed listing.json.")
        return data

    def _backup(self, reason: str) -> Path:
        backup_root = self.repository / "inventory" / "backups"
        backup_root.mkdir(exist_ok=True)
        destination = backup_root / f"{date.today().isoformat()}-{reason}"
        suffix = 1
        while destination.exists():
            suffix += 1
            destination = backup_root / f"{date.today().isoformat()}-{reason}-{suffix}"
        shutil.copytree(publisher.INVENTORY, destination, ignore=shutil.ignore_patterns("backups"))
        return destination

    def list_inventory(self, include_archived: bool = True) -> dict[str, Any]:
        listings = publisher.all_listings()
        if not include_archived:
            listings = [item for item in listings if not item.get("Archived", False)]
        return {"listings": listings}

    def get_listing(self, product_id: str) -> dict[str, Any]:
        data = self._read_listing(product_id)
        folder = self._listing_path(product_id)
        return {
            "listing": data,
            "folder": str(folder),
            "coverPath": str(folder / data["Cover image"]) if data.get("Cover image") else None,
            "imagePaths": [str(folder / image) for image in data.get("Additional images", [])],
            "reportPath": (
                str(folder / data["Condition report PDF (optional value)"])
                if data.get("Condition report PDF (optional value)")
                else None
            ),
        }

    def next_product_id(self) -> dict[str, str]:
        # This is a preview; creation is the only operation that reserves an ID.
        sequence = publisher.read_json(publisher.SEQUENCE, {"Last issued": 0}) or {}
        highest = max((int(path.name[2:]) for path in publisher.listing_dirs()), default=0)
        return {"productId": f"RA{max(highest, int(sequence.get('Last issued', 0))) + 1:04d}"}

    def _validate_record(self, record: dict[str, Any], product_id: str) -> dict[str, Any]:
        result = publisher.new_record(product_id, active=False)
        result.update({key: value for key, value in record.items() if key in result or key in {"Archived", "Date sold", "Sale price (in GBP)", "Repair history", "Acquisition information", "Testing notes"}})
        result["Product ID"] = product_id
        result["Price (in GBP)"] = self._normalise_price(result.get("Price (in GBP)"))
        if result.get("eBay link"):
            parsed = urlparse(str(result["eBay link"]))
            if parsed.scheme not in {"http", "https"} or not parsed.netloc:
                raise InventoryError("eBay link must be an http or https URL.")
        for field in ("Additional images",):
            if not isinstance(result.get(field), list):
                raise InventoryError(f"{field} must be an array.")
        if result.get("Archived"):
            result["Status"] = "sold"
            result["Active"] = False
        return result

    def create_listing(self, record: dict[str, Any]) -> dict[str, Any]:
        self._backup("before-create")
        product_id = publisher.next_product_id()
        folder = publisher.INVENTORY / product_id
        folder.mkdir(exist_ok=False)
        data = self._validate_record(record, product_id)
        publisher.save_listing(data)
        return self.get_listing(product_id)

    def update_listing(self, product_id: str, changes: dict[str, Any]) -> dict[str, Any]:
        self._backup(f"before-update-{product_id}")
        current = self._read_listing(product_id)
        current.update(changes)
        publisher.save_listing(self._validate_record(current, product_id))
        return self.get_listing(product_id)

    def set_visibility(self, product_id: str, active: bool) -> dict[str, Any]:
        data = self._read_listing(product_id)
        if active and data.get("Archived"):
            raise InventoryError("Archived listings cannot be reactivated.")
        return self.update_listing(product_id, {"Active": bool(active)})

    def archive_listing(self, product_id: str, sold_date: str, sale_price: Any = None) -> dict[str, Any]:
        try:
            date.fromisoformat(sold_date)
        except ValueError as error:
            raise InventoryError("Sale date must use YYYY-MM-DD.") from error
        updates: dict[str, Any] = {
            "Archived": True,
            "Active": False,
            "Status": "sold",
            "Date sold": sold_date,
        }
        if sale_price not in (None, ""):
            updates["Sale price (in GBP)"] = self._normalise_price(sale_price)
        return self.update_listing(product_id, updates)

    def unarchive_listing(self, product_id: str) -> dict[str, Any]:
        """Return an archived listing to the inactive inventory."""
        data = self._read_listing(product_id)
        if not data.get("Archived"):
            raise InventoryError("Only archived listings can be unarchived.")
        return self.update_listing(
            product_id,
            {
                "Archived": False,
                "Active": False,
                "Status": "available",
                "Date sold": None,
                "Sale price (in GBP)": None,
            },
        )

    def add_media(self, product_id: str, cover: str | None, images: list[str], report: str | None) -> dict[str, Any]:
        self._backup(f"before-media-{product_id}")
        data = self._read_listing(product_id)
        folder = self._listing_path(product_id)
        if cover:
            data["Cover image"] = self._copy_file(cover, folder / f"cover{Path(cover).suffix.lower()}", MEDIA_EXTENSIONS)
        if images:
            copied = list(data.get("Additional images", []))
            for image in images:
                index = len(copied) + 1
                filename = f"image-{index:02d}{Path(image).suffix.lower()}"
                copied.append(self._copy_file(image, folder / filename, MEDIA_EXTENSIONS))
            data["Additional images"] = copied
        if report:
            data["Condition report PDF (optional value)"] = self._copy_file(
                report, folder / "condition-report.pdf", {".pdf"}
            )
        publisher.save_listing(self._validate_record(data, product_id))
        return self.get_listing(product_id)

    def remove_media(self, product_id: str, filename: str) -> dict[str, Any]:
        """Remove one explicitly selected, currently referenced media file."""
        self._backup(f"before-remove-media-{product_id}")
        data = self._read_listing(product_id)
        folder = self._listing_path(product_id)
        safe_name = Path(filename).name
        if safe_name != filename:
            raise InventoryError("Media filename must not include a path.")
        if safe_name == data.get("Cover image"):
            data["Cover image"] = ""
        elif safe_name in data.get("Additional images", []):
            data["Additional images"] = [
                image for image in data["Additional images"] if image != safe_name
            ]
        elif safe_name == data.get("Condition report PDF (optional value)"):
            data["Condition report PDF (optional value)"] = ""
        else:
            raise InventoryError("That file is not referenced by this listing.")
        target = folder / safe_name
        if target.is_file():
            target.unlink()
        publisher.save_listing(self._validate_record(data, product_id))
        return self.get_listing(product_id)

    def reorder_media(self, product_id: str, images: list[str]) -> dict[str, Any]:
        """Persist a reorder of the existing additional photographs only."""
        self._backup(f"before-reorder-media-{product_id}")
        data = self._read_listing(product_id)
        current = [str(image) for image in data.get("Additional images", [])]
        requested = [Path(str(image)).name for image in images]
        if len(requested) != len(current) or set(requested) != set(current):
            raise InventoryError("Photo reorder must include every existing additional photograph exactly once.")
        data["Additional images"] = requested
        publisher.save_listing(self._validate_record(data, product_id))
        return self.get_listing(product_id)

    def regenerate(self, product_id: str | None = None) -> dict[str, Any]:
        self._backup("before-publish")
        ids = [product_id] if product_id else [item["Product ID"] for item in publisher.all_listings()]
        for listing_id in ids:
            data = self._read_listing(listing_id)
            folder = self._listing_path(listing_id)
            publisher.atomic_text(folder / "listing.html", publisher.product_page(data, folder))
        publisher.rebuild_catalog_and_collection()
        return {"published": ids, "count": len(ids)}

    def dashboard(self) -> dict[str, Any]:
        listings = publisher.all_listings()
        active = [item for item in listings if item.get("Active") and not item.get("Archived")]
        inactive = [item for item in listings if not item.get("Active") and not item.get("Archived")]
        archived = [item for item in listings if item.get("Archived")]
        incomplete = [item for item in listings if any(not item.get(field) for field in REQUIRED_FIELDS)]
        without_photos = [item for item in listings if not item.get("Cover image")]
        value = sum(Decimal(str(item.get("Price (in GBP)") or 0)) for item in active)
        return {"active": len(active), "inactive": len(inactive), "archived": len(archived), "withoutPhotos": len(without_photos), "incomplete": len(incomplete), "activeStockValue": float(value), "recent": list(reversed(listings))[:8]}

    def audit(self) -> dict[str, Any]:
        issues: list[dict[str, str]] = []
        seen: set[str] = set()
        for folder in publisher.listing_dirs():
            try:
                data = self._read_listing(folder.name)
            except InventoryError as error:
                issues.append({"severity": "error", "listing": folder.name, "message": str(error)})
                continue
            product_id = str(data.get("Product ID", ""))
            if product_id != folder.name or product_id in seen:
                issues.append({"severity": "error", "listing": folder.name, "message": "Duplicate or inconsistent product ID."})
            seen.add(product_id)
            for filename, label in ((data.get("Cover image"), "cover photograph"), (data.get("Condition report PDF (optional value)"), "condition report")):
                if filename and not (folder / Path(str(filename)).name).is_file():
                    issues.append({"severity": "warning", "listing": folder.name, "message": f"Missing {label}: {filename}"})
            if not (folder / "listing.html").is_file():
                issues.append({"severity": "warning", "listing": folder.name, "message": "Missing generated listing page."})
            if data.get("Archived") and data.get("Active"):
                issues.append({"severity": "error", "listing": folder.name, "message": "Archived listing is active."})
            if any(not data.get(field) for field in REQUIRED_FIELDS):
                issues.append({"severity": "warning", "listing": folder.name, "message": "Listing is incomplete."})
        return {"issues": issues, "passed": not any(issue["severity"] == "error" for issue in issues)}

    def export_inventory(self) -> dict[str, Any]:
        return {"format": "reboot-archive/v1", "exportedAt": date.today().isoformat(), **self.list_inventory()}

    def backups(self) -> dict[str, Any]:
        root = publisher.INVENTORY / "backups"
        return {"backups": [str(path) for path in sorted(root.iterdir())] if root.exists() else []}

    def restore_backup(self, backup_path: str) -> dict[str, Any]:
        """Restore an explicit backup, first preserving the current inventory."""
        backup_root = (publisher.INVENTORY / "backups").resolve()
        source = Path(backup_path).expanduser().resolve()
        if source.parent != backup_root or not source.is_dir():
            raise InventoryError("Backup must be a direct child of inventory/backups.")
        self._backup("before-restore")
        for folder in publisher.listing_dirs():
            shutil.rmtree(folder)
        for folder in sorted(source.iterdir()):
            if folder.is_dir() and publisher.ID_RE.fullmatch(folder.name):
                shutil.copytree(folder, publisher.INVENTORY / folder.name)
        for name in ("catalog.json", "sequence.json"):
            backup_file = source / name
            if backup_file.is_file():
                shutil.copy2(backup_file, publisher.INVENTORY / name)
        publisher.rebuild_catalog_and_collection()
        return {"restored": str(source)}
