#!/usr/bin/env python3
"""Resolve dropped local items and web links without executing them."""
import json
import os
from pathlib import Path
import stat
import sys
from urllib.parse import unquote, urlsplit

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GioUnix", "2.0")
from gi.repository import Gio, GioUnix, GLib


def icon_string(icon, fallback):
    # A themed icon string joins aliases with colons, which icon lookup does not understand.
    if icon is None:
        return fallback
    names = getattr(icon, "get_names", None)
    if callable(names):
        try:
            first = names()[0]
        except (IndexError, TypeError):
            first = None
        if first:
            return first
    text = str(icon)
    return text.split(":")[0] if text else fallback


def resolve(value):
    uri = urlsplit(value)
    if uri.scheme and uri.scheme != "file":
        if uri.scheme not in ("http", "https", "mailto"):
            raise ValueError("Unsupported URL scheme")
        label = uri.hostname or uri.path or value
        return {
            "id": "url:" + value,
            "type": "url",
            "path": value,
            "name": label,
            "icon": "internet-web-browser",
        }
    if uri.scheme:
        if uri.netloc not in ("", "localhost"):
            raise ValueError("Remote file URLs are not supported")
        path = Path(unquote(uri.path))
    else:
        path = Path(value)
    if not path.is_absolute():
        raise ValueError("An absolute path is required")
    path = Path(os.path.normpath(path))
    if path.is_dir():
        return {
            "id": "directory:" + str(path),
            "type": "directory",
            "path": str(path),
            "name": path.name or str(path),
            "icon": "folder",
        }
    if not path.is_file():
        raise ValueError("Not a local file or folder")
    if path.suffix != ".desktop":
        content_type = Gio.content_type_guess(str(path), None)[0]
        return {
            "id": "file:" + str(path),
            "type": "file",
            "path": str(path),
            "name": path.name or str(path),
            "icon": icon_string(Gio.content_type_get_icon(content_type), "text-x-generic"),
        }
    entry = GioUnix.DesktopAppInfo.new_from_filename(str(path))
    if entry is None:
        raise ValueError("Invalid desktop application entry")
    return {
        "id": "desktop:" + str(path),
        "type": "app",
        "path": str(path),
        "applicationId": GioUnix.DesktopAppInfo.get_id(entry) or path.name,
        "name": entry.get_display_name(),
        "icon": icon_string(entry.get_icon(), "application-x-executable"),
    }


def desktop_directory(create=False):
    desktop_dir = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_DESKTOP)
    desktop = Path(desktop_dir) if desktop_dir else Path.home() / "Desktop"
    if not desktop.is_absolute():
        raise ValueError("Desktop location must be an absolute path")
    if create:
        desktop.mkdir(parents=True, exist_ok=True)
    return desktop


def desktop_inventory():
    items = []
    errors = []
    desktop = desktop_directory(create=True)
    for path in sorted(desktop.iterdir(), key=lambda item: item.name.casefold()):
        if path.name.startswith("."):
            continue
        try:
            if path.suffix.lower() == ".desktop":
                app = GioUnix.DesktopAppInfo.new_from_filename(str(path))
                if app is None or not app.should_show():
                    continue
            item = resolve(str(path))
            item["source"] = "xdg-desktop"
            stat = path.lstat()
            item["sourceKey"] = f"{stat.st_dev}:{stat.st_ino}"
            items.append(item)
        except (ValueError, OSError) as error:
            errors.append(f"{path}: {error}")
    return {"ready": True, "desktopPath": str(desktop), "items": items, "errors": errors}


def write_desktop_inventory(snapshot_path):
    snapshot = Path(snapshot_path)
    if not snapshot.is_absolute():
        raise ValueError("Snapshot path must be absolute")
    snapshot.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    data = json.dumps(desktop_inventory(), ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC
    if hasattr(os, "O_NOFOLLOW"):
        flags |= os.O_NOFOLLOW
    descriptor = os.open(snapshot, flags, 0o600)
    try:
        os.fchmod(descriptor, 0o600)
        offset = 0
        while offset < len(data):
            offset += os.write(descriptor, data[offset:])
        os.fsync(descriptor)
    finally:
        os.close(descriptor)


def watch_desktop(snapshot_path):
    desktop = desktop_directory(create=True)
    monitor = Gio.File.new_for_path(str(desktop)).monitor_directory(
        Gio.FileMonitorFlags.WATCH_MOVES, None
    )
    pending = [0]

    def refresh():
        pending[0] = 0
        try:
            write_desktop_inventory(snapshot_path)
        except (ValueError, OSError, GLib.Error) as error:
            print(str(error), file=sys.stderr)
        return False

    def changed(*_args):
        if pending[0]:
            GLib.source_remove(pending[0])
        pending[0] = GLib.timeout_add(150, refresh)

    monitor.connect("changed", changed)
    write_desktop_inventory(snapshot_path)
    loop = GLib.MainLoop()
    loop.run()


def launch_desktop_file(path):
    app = GioUnix.DesktopAppInfo.new_from_filename(path)
    if app is None:
        raise ValueError("Invalid desktop application entry")
    if not app.launch([], None):
        raise RuntimeError("Could not launch desktop application entry")


def create_desktop_folder(name):
    desktop = desktop_directory(create=True)

    base = str(name).strip() or "Folder"
    if base in (".", "..") or "/" in base or "\0" in base:
        raise ValueError("Folder name must be a single path component")

    candidate = desktop / base
    suffix = 2
    while True:
        try:
            candidate.mkdir(mode=0o755)
            return resolve(str(candidate))
        except FileExistsError:
            candidate = desktop / f"{base} {suffix}"
            suffix += 1


def move_item(source_value, destination_value):
    source = Path(source_value)
    destination = Path(destination_value)
    if not source.is_absolute() or not destination.is_absolute():
        raise ValueError("Source and destination paths must be absolute")
    try:
        source_info = source.lstat()
    except OSError as error:
        raise ValueError(f"Source item is unavailable: {error}") from error
    if not destination.is_dir():
        raise ValueError("The destination must be an existing folder")
    destination = destination.resolve(strict=True)
    source_parent = source.parent.resolve(strict=True)
    if source_parent == destination:
        raise ValueError("The item is already in that folder")
    if stat.S_ISDIR(source_info.st_mode):
        source_real = source.resolve(strict=True)
        try:
            destination.relative_to(source_real)
        except ValueError:
            pass
        else:
            raise ValueError("A folder cannot be moved inside itself")
    target = destination / source.name
    if os.path.lexists(target):
        raise FileExistsError(f"An item named {source.name!r} already exists in that folder")
    source_file = Gio.File.new_for_path(str(source))
    target_file = Gio.File.new_for_path(str(target))
    if not source_file.move(target_file, Gio.FileCopyFlags.NONE, None, None):
        raise RuntimeError("The file manager reported that the move did not complete")
    return target


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--snapshot-desktop":
        try:
            write_desktop_inventory(sys.argv[2])
        except (ValueError, OSError, GLib.Error) as error:
            print(str(error), file=sys.stderr)
            sys.exit(1)
        return

    if len(sys.argv) == 3 and sys.argv[1] == "--watch-desktop":
        try:
            watch_desktop(sys.argv[2])
        except (ValueError, OSError, GLib.Error) as error:
            print(str(error), file=sys.stderr)
            sys.exit(1)
        return

    if len(sys.argv) == 3 and sys.argv[1] == "--launch-desktop-file":
        try:
            launch_desktop_file(sys.argv[2])
        except (ValueError, OSError, RuntimeError, GLib.Error) as error:
            print(str(error), file=sys.stderr)
            sys.exit(1)
        return

    if len(sys.argv) == 3 and sys.argv[1] == "--create-folder":
        try:
            item = create_desktop_folder(sys.argv[2])
            print(json.dumps({"items": [item], "errors": []}, ensure_ascii=False))
        except (ValueError, OSError) as error:
            print(json.dumps({"items": [], "errors": [str(error)]}, ensure_ascii=False))
        return

    if len(sys.argv) == 4 and sys.argv[1] == "--move-item":
        try:
            target = move_item(sys.argv[2], sys.argv[3])
            print(json.dumps({"ok": True, "destination": str(target)}, ensure_ascii=False))
        except (ValueError, FileExistsError, OSError, RuntimeError, GLib.Error) as error:
            print(str(error), file=sys.stderr)
            sys.exit(1)
        return

    if len(sys.argv) != 2:
        print(json.dumps({"items": [], "errors": ["Invalid arguments"]}, ensure_ascii=False))
        return

    items, errors, seen = [], [], set()
    for value in json.loads(sys.argv[1]):
        try:
            item = resolve(value)
            if item["id"] not in seen:
                seen.add(item["id"])
                items.append(item)
        except (ValueError, OSError) as error:
            errors.append(f"{value}: {error}")
    print(json.dumps({"items": items, "errors": errors}, ensure_ascii=False))


if __name__ == "__main__":
    main()
