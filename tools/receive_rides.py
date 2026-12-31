"""Receive rides from the iPhone and keep every one.

Usage:
    python tools/receive_rides.py FOLDER --login YOU [--map MAP] [--port 8766]

The app sends each ride as one SQLite file. This saves it in FOLDER, which should be a
private folder outside the repo, because rides show where you live.

It listens on this computer only. Tailscale Serve passes requests on to it and says who
sent them, so only YOU, your Tailscale login, gets an answer:

    tailscale serve --bg --set-path /rides http://127.0.0.1:8766

There are four requests, and none can delete or replace a ride:

    GET /rides/       list the rides that are here, with their size and the map's SHA-256
    PUT /rides/NAME   save one; the answer holds the saved file's SHA-256
    PUT /rides/names  save what you call your rides; the answer holds every name that's here
    GET /rides/map    get MAP, the file from make_map.py; the app asks when its SHA-256 is new

A ride is written under a temporary name, and gets its real one only after it turns out
to be one whole ride.

You can name a ride after it was sent, so names are kept beside the rides, in names.json:

    {"BikeLogger-2027-01-05T181502Z.sqlite": "Lake loop"}

Names are sent the same way. A new one takes the place of an old one for the same ride,
and the rest stay, so an app that has lost its names can't clear them here.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import socket
import sqlite3
import sys
import tempfile
import threading
from datetime import datetime
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PORT = 8766
# About 12 hours of riding.
MAX_BYTES = 500 * 1024 * 1024
KEEP_FREE_BYTES = 1024 * 1024 * 1024
DRAFT_PREFIX = ".receiving-"
NAMES_FILE = "names.json"
# About 10,000 names.
MAX_NAMES_BYTES = 1024 * 1024
CHUNK = 64 * 1024


class Refused(Exception):
    """A request that gets an error for an answer."""

    def __init__(self, status: HTTPStatus, reason: str) -> None:
        super().__init__(reason)
        self.status = status


def is_ride_name(name: str) -> bool:
    """Whether `name` is one the app writes, such as BikeLogger-2027-01-05T181502Z.sqlite.
    Anything else could reach outside the folder."""
    match = re.fullmatch(r"BikeLogger-([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6})Z\.sqlite", name)
    if not match:
        return False
    try:
        datetime.strptime(match[1], "%Y-%m-%dT%H%M%S")
    except ValueError:
        return False
    return True


def read_names(data: bytes) -> dict[str, str] | None:
    """What each ride is called, by its file. None if `data` holds anything else."""
    try:
        names = json.loads(data)
    except ValueError:
        return None
    if not isinstance(names, dict):
        return None
    if not all(is_ride_name(ride) and isinstance(name, str) for ride, name in names.items()):
        return None
    return names


def is_whole_ride(path: Path) -> bool:
    """Whether the file is a database SQLite finds whole, with one finished ride in it."""
    try:
        database = sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro&immutable=1", uri=True)
    except sqlite3.Error:
        return False
    try:
        return (
            database.execute("PRAGMA quick_check").fetchall() == [("ok",)]
            and database.execute("PRAGMA foreign_key_check").fetchone() is None
            and database.execute("SELECT count(*), count(end_ms) FROM ride").fetchone() == (1, 1)
        )
    except sqlite3.Error:
        return False
    finally:
        database.close()


def sha256(path: Path) -> str:
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


class Body:
    """What a request carries. Counts what's left, so it never reads into the next request."""

    def __init__(self, file, length: int) -> None:
        self._file = file
        self.left = length

    def read(self, size: int) -> bytes:
        chunk = self._file.read(min(size, self.left))
        self.left -= len(chunk)
        return chunk


class Rides:
    """The folder, and the only ways to use it."""

    def __init__(self, folder: Path) -> None:
        self.folder = folder
        self._lock = threading.Lock()
        # Left by a computer that went off in the middle of one.
        for draft in folder.glob(f"{DRAFT_PREFIX}*"):
            draft.unlink(missing_ok=True)

    def list(self) -> list[str]:
        return sorted(path.name for path in self.folder.iterdir() if is_ride_name(path.name))

    def size(self) -> int:
        """What the rides take, in bytes. The app says so when it gets to be a lot."""
        return sum((self.folder / name).stat().st_size for name in self.list())

    def save(self, name: str, body: Body) -> tuple[bool, str]:
        """Saves `body` as `name`. Returns whether the file is new, and its SHA-256."""
        if not is_ride_name(name):
            raise Refused(HTTPStatus.BAD_REQUEST, "that isn't a ride's name")
        if body.left > MAX_BYTES:
            raise Refused(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, f"a ride can't be over {MAX_BYTES:,} bytes")
        if shutil.disk_usage(self.folder).free - body.left < KEEP_FREE_BYTES:
            raise Refused(HTTPStatus.INSUFFICIENT_STORAGE, "there's no room for the ride")

        handle, draft_name = tempfile.mkstemp(prefix=DRAFT_PREFIX, dir=self.folder)
        draft = Path(draft_name)
        try:
            with os.fdopen(handle, "wb") as file:
                while body.left:
                    chunk = body.read(CHUNK)
                    if not chunk:
                        raise Refused(HTTPStatus.BAD_REQUEST, "the ride was cut short")
                    file.write(chunk)
                file.flush()
                os.fsync(file.fileno())
            if not is_whole_ride(draft):
                raise Refused(HTTPStatus.UNPROCESSABLE_ENTITY, "that isn't one whole ride")
            digest = sha256(draft)
            target = self.folder / name
            with self._lock:
                if target.exists():
                    if sha256(target) == digest:
                        return False, digest
                    raise Refused(HTTPStatus.CONFLICT, "another ride has that name")
                draft.rename(target)
            return True, digest
        finally:
            draft.unlink(missing_ok=True)

    def save_names(self, body: Body) -> dict[str, str]:
        """Adds the names in `body` to the ones here. Returns all of them."""
        if body.left > MAX_NAMES_BYTES:
            raise Refused(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, f"names can't be over {MAX_NAMES_BYTES:,} bytes")
        new = read_names(body.read(body.left))
        if new is None:
            raise Refused(HTTPStatus.UNPROCESSABLE_ENTITY, "those aren't names of rides")

        target = self.folder / NAMES_FILE
        with self._lock:
            old = read_names(target.read_bytes()) if target.exists() else {}
            if old is None:
                # Starting over would lose every name in it.
                raise Refused(HTTPStatus.INTERNAL_SERVER_ERROR, f"{NAMES_FILE} is damaged, so it was left alone")
            names = old | new
            handle, draft_name = tempfile.mkstemp(prefix=DRAFT_PREFIX, dir=self.folder)
            draft = Path(draft_name)
            try:
                with os.fdopen(handle, "w", encoding="ascii") as file:
                    json.dump(names, file, indent=2, sort_keys=True)
                    file.flush()
                    os.fsync(file.fileno())
                draft.replace(target)
            finally:
                draft.unlink(missing_ok=True)
        return names


class Handler(BaseHTTPRequestHandler):
    server: Receiver
    protocol_version = "HTTP/1.1"
    server_version = "BikeLogger"
    sys_version = ""
    # Seconds without a byte before a connection is given up.
    timeout = 30

    def do_GET(self) -> None:
        self._answer(self._get)

    def do_PUT(self) -> None:
        self._answer(self._put)

    def _answer(self, handle) -> None:
        length = self.headers.get("Content-Length", "")
        self.body = Body(self.rfile, int(length)) if re.fullmatch(r"[0-9]{1,18}", length) else None
        try:
            self._check_login()
            handle()
        except Refused as refusal:
            self.close_connection = True
            self._discard_body()
            self._send_json(refusal.status, {"error": str(refusal)})
            print(f"refused, {refusal.status.value}: {refusal}", flush=True)
        except OSError as error:
            self.close_connection = True
            print(f"failed: {error}", flush=True)
            try:
                self._discard_body()
                self._send_json(HTTPStatus.INTERNAL_SERVER_ERROR, {"error": "the computer couldn't save it"})
            except OSError:
                pass  # The phone is gone, and will try again.

    def _discard_body(self) -> None:
        """Reads what a refused request still sends. Closing on it would cut the line before the phone reads why."""
        if self.body and self.body.left <= MAX_BYTES:
            while self.body.read(CHUNK):
                pass

    def _check_login(self) -> None:
        # Serve removes any login the sender wrote and adds the real one.
        logins = self.headers.get_all("Tailscale-User-Login", [])
        if len(logins) != 1 or logins[0].strip().casefold() != self.server.login:
            raise Refused(HTTPStatus.FORBIDDEN, "this computer doesn't know you")

    def _name(self) -> str:
        """The part after /rides/. Serve takes that off, and a request straight to the port has it."""
        return self.path.removeprefix("/rides").removeprefix("/")

    def _get(self) -> None:
        name = self._name()
        if name == "map":
            data = self.server.map_bytes()
            if data is None:
                raise Refused(HTTPStatus.NOT_FOUND, "there's no map here")
            self._send(HTTPStatus.OK, "application/vnd.sqlite3", data)
            print("sent: the map", flush=True)
            return
        if name:
            raise Refused(HTTPStatus.NOT_FOUND, "rides can be listed, not read")
        data = self.server.map_bytes()
        digest = hashlib.sha256(data).hexdigest() if data is not None else None
        rides = self.server.rides
        self._send_json(HTTPStatus.OK, {"rides": rides.list(), "map": digest, "size": rides.size()})

    def _put(self) -> None:
        if self.body is None:
            raise Refused(HTTPStatus.LENGTH_REQUIRED, "the size is missing")
        name = self._name()
        if name == "names":
            self._send_json(HTTPStatus.OK, {"names": self.server.rides.save_names(self.body)})
            print("saved: the names", flush=True)
            return
        is_new, digest = self.server.rides.save(name, self.body)
        self._send_json(HTTPStatus.CREATED if is_new else HTTPStatus.OK, {"name": name, "sha256": digest})
        print(f"{'saved' if is_new else 'already here'}: {name}", flush=True)

    def _send_json(self, status: HTTPStatus, value: dict) -> None:
        self._send(status, "application/json", json.dumps(value).encode())

    def _send(self, status: HTTPStatus, kind: str, data: bytes) -> None:
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        if self.close_connection:
            self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, format: str, *args) -> None:
        """Nothing: the lines above say what matters, and a hidden window has no stderr."""


class Receiver(ThreadingHTTPServer):
    daemon_threads = True
    # On Windows, reusing an address would let a second program share the port.
    allow_reuse_address = os.name != "nt"

    def __init__(self, folder: Path, login: str, port: int = PORT, map_file: Path | None = None) -> None:
        self.rides = Rides(folder)
        self.map_file = map_file
        self.login = login.strip().casefold()
        super().__init__(("127.0.0.1", port), Handler)

    def map_bytes(self) -> bytes | None:
        """None if it can't be read. Rides come first, so that never stops them."""
        try:
            return self.map_file.read_bytes() if self.map_file else None
        except OSError:
            return None

    def server_bind(self) -> None:
        if os.name == "nt":
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        super().server_bind()

    def handle_error(self, request, client_address) -> None:
        """Serve drops connections it no longer needs, which isn't worth a page of errors."""
        if not isinstance(sys.exc_info()[1], ConnectionError):
            super().handle_error(request, client_address)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Receive rides from the iPhone and keep every one.")
    parser.add_argument("folder", type=Path)
    parser.add_argument("--login", required=True, help="your Tailscale login; nobody else gets an answer")
    parser.add_argument("--map", type=Path, help="the map for the app, made by make_map.py")
    parser.add_argument("--port", type=int, default=PORT)
    args = parser.parse_args(argv)
    if not args.login.strip():
        parser.error("--login can't be empty")
    if not args.folder.is_dir():
        print(f"{args.folder}: there's no such folder; make a private one for the rides")
        return 2
    try:
        receiver = Receiver(args.folder, args.login, args.port, args.map)
    except OSError as error:
        print(f"port {args.port}: can't listen, is it already running? {error}")
        return 2
    with receiver:
        print(f"waiting for rides on 127.0.0.1:{receiver.server_address[1]}", flush=True)
        try:
            receiver.serve_forever()
        except KeyboardInterrupt:
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
