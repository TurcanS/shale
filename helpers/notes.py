"""The desktop Note card's one running note: lines of text with a done mark, readable by you only."""
import json

from errors import RequestError
from storage import atomic_json

MAX_LINES = 50
MAX_TEXT = 200


def note_line(line):
    """A note line as stored, or None: one line of text and whether it is done."""
    if not (isinstance(line, dict) and set(line) == {"text", "done"} and isinstance(line["text"], str) and type(line["done"]) is bool):
        return None
    text = " ".join(line["text"].split())
    return {"text": text, "done": line["done"]} if 0 < len(text) <= MAX_TEXT else None


class Note:
    """`write(path, value)` saves JSON whole; the helper passes its own, which also keeps its state folder private."""
    def __init__(self, path, write=atomic_json):
        self.path, self.write = path, write

    def lines(self):
        try:
            lines = json.loads(self.path.read_text())
        except (OSError, ValueError):
            return []
        return [line for line in map(note_line, lines) if line][-MAX_LINES:] if isinstance(lines, list) else []

    def replace(self, lines):
        """The whole note, as the card edits it."""
        checked = [note_line(line) for line in lines] if isinstance(lines, list) and len(lines) <= MAX_LINES else [None]
        if None in checked:
            raise RequestError("invalid", f"A note holds up to {MAX_LINES} lines of up to {MAX_TEXT} characters.")
        self.write(self.path, checked)
        return checked

    def add(self, text):
        """A line from Find ("note …") or the card; the oldest lines make room once the note is full."""
        line = note_line({"text": text, "done": False})
        if line is None:
            raise RequestError("invalid", f"Write a line of up to {MAX_TEXT} characters.")
        lines = (self.lines() + [line])[-MAX_LINES:]
        self.write(self.path, lines)
        return lines
