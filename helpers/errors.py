"""The one error a request answers with: a code the shell acts on and a message in plain words it can show."""


class RequestError(Exception):
    """code: invalid, unavailable, failed, timeout, cancelled or permission."""
    def __init__(self, code, message):
        self.code, self.message = code, message
        super().__init__(message)
