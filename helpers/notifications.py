"""Notifications kept across restarts while Settings → Notifications keeps them: the last week, up to 200, with only
the fields the shell shows."""
import json
import time

from errors import RequestError
from storage import atomic_json

KEEP_SECONDS = 7 * 86400
MAX_ENTRIES = 200
FIELDS = ("id", "summary", "body", "appName", "appIcon", "urgency", "timestamp")


class History:
    """`write_json(path, value)` saves JSON whole; the helper passes its own, which also keeps its state folder private."""
    def __init__(self, path, clock=time.time, write_json=atomic_json):
        self.path, self.clock, self.write_json = path, clock, write_json

    def cutoff(self):
        return (self.clock() - KEEP_SECONDS) * 1000

    def read(self, keep):
        if not keep:
            return []
        try:
            history = json.loads(self.path.read_text())
        except (OSError, ValueError):
            history = []
        if not isinstance(history, list):
            return []
        return [x for x in history if isinstance(x, dict) and x.get("timestamp", 0) > self.cutoff()][:MAX_ENTRIES]

    def write(self, entries, keep):
        """Saves the shell's list; with keeping off, the file goes."""
        if not keep:
            self.path.unlink(missing_ok=True)
            return
        if not isinstance(entries, list):
            raise RequestError("invalid", "Expected notification entries.")
        cutoff = self.cutoff()
        self.write_json(self.path, [{k: x[k] for k in FIELDS if k in x} for x in entries[:MAX_ENTRIES]
                                if isinstance(x, dict) and x.get("timestamp", 0) > cutoff])
