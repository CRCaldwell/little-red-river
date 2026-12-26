"""Downloads with a time limit for a whole source, so that one slow agency can't use up the collector's run (R-02).

A request's own timeout only limits each wait for the next bytes. A `Deadline` covers everything asked of one source: when it is
spent, its remaining requests fail at once, the collector goes on without them, and the readings still get published.
"""
from __future__ import annotations

import http.client
import time
import urllib.request


class Deadline:
    """`seconds` for one source, counted from its first request."""

    def __init__(self, what: str, seconds: float):
        self.what, self.seconds, self.end = what, seconds, None

    def left(self) -> float:
        now = time.monotonic()
        if self.end is None:
            self.end = now + self.seconds
        if now >= self.end:
            raise TimeoutError(f"{self.what}: the {self.seconds:.0f} seconds for this source are used up")
        return self.end - now


def fetch(req: urllib.request.Request, timeout: float, within: Deadline | None = None) -> bytes:
    """The whole answer. Read piece by piece, because a server that sends a few bytes at a time never reaches `timeout`."""
    def wait() -> float:
        return min(timeout, within.left()) if within else timeout
    with urllib.request.urlopen(req, timeout=wait()) as r:
        out = bytearray()
        while piece := r.read1(1 << 16):
            out += piece
            wait()
        if left := getattr(r, "length", None):  # read1() says nothing when the connection ended too early
            raise http.client.IncompleteRead(bytes(out), left)
        return bytes(out)
