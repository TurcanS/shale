"""How the helper keeps its files: JSON written whole, in a folder only you can read."""
import json
import os
import tempfile


def atomic_json(path, value):
    """Writes `value` as JSON to `path`: a reader sees the old file or the new one, never part of either. A missing
    folder is made readable by you only."""
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, name = tempfile.mkstemp(prefix=".shale-", dir=path.parent)
    try:
        with os.fdopen(fd, "w") as stream:
            json.dump(value, stream, ensure_ascii=False)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)
