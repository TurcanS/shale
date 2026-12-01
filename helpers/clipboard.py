"""Clipboard history and pins, over cliphist and wl-copy. Pins live outside cliphist, so a wipe or cliphist's own
trimming never takes them. Everything outside this module comes in through Clipboard's arguments: the folders it
keeps pins and previews in, how it runs a command, and how it looks at the disk without waiting on a hung mount."""
import asyncio
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import tempfile
from urllib.parse import unquote, urlsplit

from errors import RequestError

ENTRY_ID = re.compile(r"[0-9]+")

def clipboard_entry(value):
    """A cliphist list line ("id<TAB>preview") from a request, or an "invalid" error."""
    entry = str(value or "")
    if not ENTRY_ID.fullmatch(entry.partition("\t")[0]) or "\n" in entry:
        raise RequestError("invalid", "Select a clipboard entry.")
    return entry


BINARY_ENTRY = re.compile(r"^\[\[ binary data (?P<size>[\d.]+ \w+) (?P<kind>\w+)(?: (?P<width>\d+)x(?P<height>\d+))? \]\]$")


def clipboard_label(text):
    """Readable label for cliphist's binary summaries, e.g. "Image · PNG · 1920×1080 · 1.2 MiB"."""
    match = BINARY_ENTRY.match(text.strip()) if "[[" in text[:4] else None
    if not match:
        return ""
    kind = match["kind"].lower()
    image = kind in ("png", "jpeg", "jpg", "gif", "webp", "bmp", "svg", "tiff", "avif")
    parts = ["Image" if image else "Data", match["kind"].upper()]
    if match["width"]:
        parts.append(match["width"] + "×" + match["height"])
    parts.append(match["size"])
    return " · ".join(parts)


# Six or eight digits only: "#123" and "#bad" are far more often issue numbers and hashtags.
HEX_COLOR = re.compile(r"#([0-9a-f]{6}|[0-9a-f]{8})", re.IGNORECASE)
RGB_COLOR = re.compile(r"rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(?:,\s*\d*\.?\d+%?\s*)?\)", re.IGNORECASE)


def clipboard_color(text):
    """"#rrggbb" for a copied hex or rgb() color, else "". Alpha is dropped: QML reads #aarrggbb."""
    if match := HEX_COLOR.fullmatch(text):
        return "#" + match[1][:6].lower()
    if (match := RGB_COLOR.fullmatch(text)) and all(int(channel) <= 255 for channel in match.groups()):
        return "#" + ''.join(f"{int(channel):02x}" for channel in match.groups())
    return ""


LINK = re.compile(r"https?://\S+", re.IGNORECASE)


def clipboard_link(text):
    if not LINK.fullmatch(text):
        return False
    try:
        return bool(urlsplit(text).hostname)
    except ValueError:
        return False


def clipboard_path(text):
    """The existing local file or folder a copied path or file:// URL names, else None."""
    if "\n" in text:
        return None
    if text.startswith("file://"):
        try:
            parts = urlsplit(text)
        except ValueError:
            return None
        if parts.netloc not in ("", "localhost"):
            return None
        text = unquote(parts.path)
    elif not text.startswith(("/", "~/")):
        return None
    try:
        path = Path(text).expanduser()
        return path if path.is_absolute() and path.exists() else None
    except (OSError, ValueError, RuntimeError):
        return None


def clipboard_kind(text):
    """A color or link in a cliphist preview line, which ends in "…" when cut. Most lines are neither,
    so the first character settles them before any pattern runs. Paths need the disk: see path_kinds."""
    first = text[:1]
    if first in ("#", "r", "R") and (color := clipboard_color(text)):
        return {"kind": "color", "color": color}
    if first in ("h", "H") and clipboard_link(text.removesuffix("…")):
        return {"kind": "link"}
    return {}


def path_kinds(texts):
    """{"kind": "path", "folder": bool} for each text naming an existing file or folder, else None."""
    paths = [clipboard_path(text) for text in texts]
    return [{"kind": "path", "folder": path.is_dir()} if path else None for path in paths]


def clipboard_target(text):
    """What Open does with a full clipboard entry: a link opens; a file is only shown in its folder,
    since anything can put a path on the clipboard and opening it could run it."""
    if clipboard_link(text):
        return {"url": text}
    if path := clipboard_path(text):
        return {"path": str(path if path.is_dir() else path.parent)}
    return None


PIN_ID = re.compile(r"[0-9a-f]{16}")
PIN_FILE = re.compile(r"[0-9a-f]{16}\.(png|jpg|data)")
MAX_PINS = 50
# The largest entry pinned or previewed: 20 MiB.
MAX_ENTRY = 20 * 1024 * 1024


def ambiguous_preview(text):
    """cliphist's preview line doesn't settle what an entry holds: images of one size share a line, and long
    text is cut."""
    return text.endswith("…") or bool(clipboard_label(text))


def image_extension(data):
    return ".png" if data.startswith(b"\x89PNG\r\n\x1a\n") else ".jpg" if data.startswith(b"\xff\xd8\xff") else None


def as_text(data):
    """A whole entry as text for Open, or "" for one too long or not text."""
    try:
        return data.decode().strip() if len(data) <= 65536 else ""
    except UnicodeDecodeError:
        return ""


class Clipboard:
    """The clipboard requests. `run(*args, data=None)` returns a command's output or raises RequestError (cliphist and
    wl-copy); `probe(function, *args, timeout)` runs a disk check apart from the other threads; `pins` holds pinned
    entries (an index of {"pin", "text" (cliphist's preview line), "file", "sha"} and each entry's full contents beside
    it, readable by you only) and `cache` the image previews."""

    def __init__(self, pins, cache, run, probe):
        self.pins_folder, self.cache, self.run, self.probe = Path(pins), Path(cache), run, probe
        # Entries deleted, and wipes so far: a preview still being decoded for one must not be saved after.
        self.deleted, self.wipes = set(), 0
        self.pin_lock = asyncio.Lock()
        # sha1 of history entries' contents by cliphist id, worked out only for entries that look like a pin, and of
        # pins saved before they carried their own.
        self.hashes, self.pin_hashes = {}, {}

    async def request(self, action, p):
        """One clipboard request: list, text, thumbnail, copy, open, delete, pin, unpin, clear or write."""
        handler = getattr(self, "do_" + action, None) if re.fullmatch(r"[a-z]+", action) else None
        if handler is None:
            raise RequestError("invalid", "Unknown clipboard operation.")
        return await handler(p)

    # ---- pins

    def saved_pins(self):
        try:
            pins = json.loads((self.pins_folder / "pins.json").read_text())
        except (OSError, ValueError):
            return []
        if not isinstance(pins, list):
            return []
        pins = [pin for pin in pins if isinstance(pin, dict) and isinstance(pin.get("text"), str)
                and PIN_ID.fullmatch(str(pin.get("pin", ""))) and PIN_FILE.fullmatch(str(pin.get("file", "")))]
        for pin in pins:
            # Pins saved before they carried their contents' hash get it from their file.
            if not re.fullmatch(r"[0-9a-f]{40}", str(pin.get("sha", ""))):
                if pin["pin"] not in self.pin_hashes:
                    try:
                        self.pin_hashes[pin["pin"]] = hashlib.sha1((self.pins_folder / pin["file"]).read_bytes()).hexdigest()
                    except OSError:
                        self.pin_hashes[pin["pin"]] = ""
                pin["sha"] = self.pin_hashes[pin["pin"]]
        return pins

    def save_pins(self, pins):
        self.pins_folder.mkdir(parents=True, exist_ok=True, mode=0o700)
        fd, name = tempfile.mkstemp(prefix=".shale-", dir=self.pins_folder)
        try:
            with os.fdopen(fd, "w") as stream:
                json.dump(pins, stream, ensure_ascii=False)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(name, self.pins_folder / "pins.json")
        finally:
            if os.path.exists(name):
                os.unlink(name)

    def find_pin(self, identity, pins=None):
        """The pin with this id, else an error; the file name was checked when the index was read."""
        pins = self.saved_pins() if pins is None else pins
        pin = next((pin for pin in pins if pin["pin"] == identity), None) if PIN_ID.fullmatch(str(identity)) else None
        if pin is None:
            raise RequestError("invalid", "That pin is gone.")
        return pin

    def pin_data(self, pin):
        try:
            return (self.pins_folder / pin["file"]).read_bytes()
        except OSError:
            raise RequestError("failed", "This pin's contents are missing. Unpin it.") from None

    async def entry_hash(self, line):
        """sha1 of a history entry's contents ("" if it can't be read), remembered by its cliphist id."""
        identity = line.partition("\t")[0]
        if identity not in self.hashes:
            if len(self.hashes) > 2000:
                self.hashes.clear()
            try:
                self.hashes[identity] = hashlib.sha1(await self.run("cliphist", "decode", data=line.encode())).hexdigest()
            except RequestError:
                return ""
        return self.hashes[identity]

    async def same_as_pin(self, line, pins):
        """Whether a history line holds what one of `pins` holds. The preview line settles it for short text;
        images and cut text are compared by their contents."""
        text = line.partition("\t")[2]
        matches = [pin for pin in pins if pin["text"] == text]
        if not matches:
            return False
        if not ambiguous_preview(text) or not all(pin["sha"] for pin in matches):
            return True
        return await self.entry_hash(line) in {pin["sha"] for pin in matches}

    async def target(self, data):
        """Where Open goes for an entry's contents; the full entry decides, since previews are cut and flattened."""
        try:
            target = await self.probe(clipboard_target, as_text(data), timeout=3)
        except asyncio.TimeoutError:
            raise RequestError("failed", "That location isn't responding.") from None
        if not target:
            raise RequestError("invalid", "This entry can't be opened.")
        return target

    # ---- requests

    async def do_write(self, p):
        await self.run("wl-copy", data=str(p.get("text", "")).encode())
        return {"done": True}

    async def do_list(self, p):
        data = (await self.run("cliphist", "list")).decode(errors="replace")
        query = str(p.get("query", "")).casefold()
        try:
            limit = float(p.get("limit", 100))
        except (TypeError, ValueError):
            limit = math.nan
        if not math.isfinite(limit):
            raise RequestError("invalid", "limit must be a number.")
        limit = min(1000, max(1, int(limit)))
        saved, pins = self.saved_pins(), []
        for pin in saved:
            if query in pin["text"].casefold():
                entry = {"pin": pin["pin"], "text": pin["text"]}
                if label := clipboard_label(pin["text"]):
                    entry["label"] = label
                    if not pin["file"].endswith(".data"):
                        entry["image"] = str(self.pins_folder / pin["file"])
                pins.append(entry)
        # Copying a pin puts it back in cliphist; it shows once, as the pin.
        pinned = {pin["text"] for pin in saved}
        entries = []
        for line in data.splitlines():
            identity, _, text = line.partition("\t")
            if query in text.casefold() and not (text in pinned and await self.same_as_pin(line, saved)):
                entry = {"id": identity, "text": text, "raw": line}
                label = clipboard_label(text)
                if label:
                    entry["label"] = label
                entries.append(entry)
            if len(entries) >= limit:
                break
        paths = []
        for entry in pins + entries:
            text = entry["text"].strip()
            if "label" in entry:
                continue
            if kind := clipboard_kind(text):
                entry.update(kind)
            elif text.startswith(("/", "~/", "file://")) and not text.endswith("…"):
                paths.append((entry, text))
        if paths:
            try:
                kinds = await self.probe(path_kinds, [text for _, text in paths], timeout=1)
            except asyncio.TimeoutError:
                # A hung network mount must not hold up the list; paths just go unmarked.
                kinds = []
            for (entry, _), kind in zip(paths, kinds):
                if kind:
                    entry.update(kind)
        return {"entries": entries, "pins": pins}

    async def do_thumbnail(self, p):
        entry = clipboard_entry(p.get("entry"))
        identity = entry.partition("\t")[0]
        wipes = self.wipes
        data = await self.run("cliphist", "decode", data=entry.encode())
        if identity in self.deleted or wipes != self.wipes:
            return {"path": ""}
        extension = image_extension(data)
        if extension is None or len(data) > MAX_ENTRY:
            return {"path": ""}
        folder = self.cache
        folder.mkdir(parents=True, exist_ok=True, mode=0o700)
        def modified(path):
            try:
                return path.stat().st_mtime
            except OSError:  # removed by another request meanwhile
                return 0
        for stale in sorted(folder.glob("*"), key=modified, reverse=True)[31:]:
            stale.unlink(missing_ok=True)
        path = folder / (identity + extension)
        # Written whole and private before it takes its name: the shell may be loading the old one.
        fd, name = tempfile.mkstemp(prefix=".shale-", dir=folder)
        try:
            with os.fdopen(fd, "wb") as stream:
                stream.write(data)
            os.replace(name, path)
        finally:
            if os.path.exists(name):
                os.unlink(name)
        return {"path": str(path)}

    async def do_pin(self, p):
        entry = clipboard_entry(p.get("entry"))
        text = entry.partition("\t")[2]
        async with self.pin_lock:
            pins = self.saved_pins()
            if any(pin["text"] == text for pin in pins) and not ambiguous_preview(text):
                return {"done": True}
            if len(pins) >= MAX_PINS:
                raise RequestError("invalid", f"Up to {MAX_PINS} pins. Unpin one first.")
            data = await self.run("cliphist", "decode", data=entry.encode())
            if len(data) > MAX_ENTRY:
                raise RequestError("invalid", "This entry is too large to pin.")
            # Two images of one size share a preview line; what they hold tells them apart.
            sha = hashlib.sha1(data).hexdigest()
            if any(pin["sha"] == sha for pin in pins):
                return {"done": True}
            identity = os.urandom(8).hex()
            self.pins_folder.mkdir(parents=True, exist_ok=True, mode=0o700)
            path = self.pins_folder / (identity + (image_extension(data) or ".data"))
            with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as stream:
                stream.write(data)
            self.save_pins([{"pin": identity, "text": text, "file": path.name, "sha": sha}] + pins)
        return {"done": True}

    async def do_unpin(self, p):
        async with self.pin_lock:
            pins = self.saved_pins()
            pin = self.find_pin(p.get("pin"), pins)
            self.save_pins([x for x in pins if x is not pin])
            (self.pins_folder / pin["file"]).unlink(missing_ok=True)
        # Removing (not just unpinning) also takes the copies the pin hid from history.
        if p.get("forget") is True:
            for line in (await self.run("cliphist", "list")).decode(errors="replace").splitlines():
                if ENTRY_ID.fullmatch(line.partition("\t")[0]) and await self.same_as_pin(line, [pin]):
                    await self.run("cliphist", "delete", data=line.encode())
        return {"done": True}

    async def do_text(self, p):
        """The full text for the preview (cliphist's list line is cut and flattened); "" for images and other data."""
        if "pin" in p:
            data = self.pin_data(self.find_pin(p.get("pin")))
        else:
            data = await self.run("cliphist", "decode", data=clipboard_entry(p.get("entry")).encode())
        try:
            text = data[:65536].decode()
        except UnicodeDecodeError as error:
            # Cut inside a character: keep what came before it; anything else isn't text.
            text = data[:error.start].decode() if len(data) > 65536 and error.start > 65532 else ""
        return {"text": text, "cut": len(data) > 65536 and text != ""}

    async def contents(self, p):
        """A request's entry or pin, whole."""
        if "pin" in p:
            return self.pin_data(self.find_pin(p.get("pin")))
        return await self.run("cliphist", "decode", data=clipboard_entry(p.get("entry")).encode())

    async def do_copy(self, p):
        await self.run("wl-copy", data=await self.contents(p))
        return {"done": True}

    async def do_open(self, p):
        return await self.target(await self.contents(p))

    async def do_delete(self, p):
        entry = clipboard_entry(p.get("entry"))
        await self.run("cliphist", "delete", data=entry.encode())
        # The preview is a full copy of the image; it goes with the entry.
        identity = entry.partition("\t")[0]
        self.deleted.add(identity)
        for extension in (".png", ".jpg"):
            (self.cache / (identity + extension)).unlink(missing_ok=True)
        return {"done": True}

    async def do_clear(self, p):
        await self.run("cliphist", "wipe")
        self.wipes += 1
        shutil.rmtree(self.cache, ignore_errors=True)
        return {"done": True}
