"""Tests for receive_rides.py: a whole ride is kept, and nothing else gets in or goes away.

Run from the repo root:
    python -m pytest tools
"""

from __future__ import annotations

import hashlib
import http.client
import json
import re
import socket
import sqlite3
import subprocess
import sys
import threading
from collections.abc import Iterator
from pathlib import Path

import pytest

import receive_rides

YOU = "you@example.com"
NAME = "BikeLogger-2027-01-05T181502Z.sqlite"
LATER = "BikeLogger-2027-01-07T080010Z.sqlite"


def make_ride(path: Path, value: float = 1.5, rides: int = 1, end: int | None = 9000, broken_key: bool = False) -> bytes:
    database = sqlite3.connect(path)
    database.executescript(
        """
        CREATE TABLE ride (id INTEGER PRIMARY KEY, end_ms INTEGER);
        CREATE TABLE motion_sample (ride_id INTEGER REFERENCES ride (id), t_ms INTEGER, accel_x REAL);
        """
    )
    database.executemany("INSERT INTO ride VALUES (?, ?)", [(n + 1, end) for n in range(rides)])
    database.executemany("INSERT INTO motion_sample VALUES (?, ?, ?)", [(9 if broken_key else 1, n, value) for n in range(3000)])
    database.commit()
    database.close()
    return path.read_bytes()


@pytest.fixture
def ride(tmp_path: Path) -> bytes:
    return make_ride(tmp_path / "made.sqlite")


@pytest.fixture
def folder(tmp_path: Path) -> Path:
    path = tmp_path / "rides"
    path.mkdir()
    return path


@pytest.fixture
def receiver(folder: Path) -> Iterator[receive_rides.Receiver]:
    with receive_rides.Receiver(folder, YOU, port=0) as server:
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.01})
        thread.start()
        yield server
        server.shutdown()
        thread.join()


@pytest.fixture
def ask(receiver: receive_rides.Receiver):
    def _ask(method: str, path: str, body: bytes | None = None, login: str | None = YOU, headers: dict[str, str] | None = None):
        connection = http.client.HTTPConnection("127.0.0.1", receiver.server_address[1], timeout=10)
        sent = dict(headers or {})
        if login is not None:
            sent["Tailscale-User-Login"] = login
        try:
            connection.request(method, path, body=body, headers=sent)
            response = connection.getresponse()
            return response.status, response.read()
        finally:
            connection.close()

    return _ask


def files(folder: Path) -> list[str]:
    return sorted(p.name for p in folder.iterdir())


def test_a_ride_is_saved_byte_for_byte_and_listed(ask, folder: Path, ride: bytes) -> None:
    assert json.loads(ask("GET", "/rides/")[1]) == {"rides": [], "map": None, "size": 0}
    status, answer = ask("PUT", f"/rides/{NAME}", ride)
    assert status == 201
    assert json.loads(answer) == {"name": NAME, "sha256": hashlib.sha256(ride).hexdigest()}
    assert (folder / NAME).read_bytes() == ride

    (folder / "notes.txt").write_text("mine")
    status, answer = ask("GET", "/rides/")
    assert (status, json.loads(answer)) == (200, {"rides": [NAME], "map": None, "size": len(ride)})


def test_the_path_works_without_the_prefix_too(ask, ride: bytes) -> None:
    """Tailscale Serve takes /rides off."""
    assert ask("PUT", f"/{NAME}", ride)[0] == 201
    assert json.loads(ask("GET", "/")[1])["rides"] == [NAME]


def test_a_ride_is_never_written_over(ask, folder: Path, ride: bytes, tmp_path: Path) -> None:
    ask("PUT", f"/rides/{NAME}", ride)
    assert ask("PUT", f"/rides/{NAME}", ride)[0] == 200
    assert ask("PUT", f"/rides/{NAME}", make_ride(tmp_path / "other.sqlite", value=2.5))[0] == 409
    assert (folder / NAME).read_bytes() == ride
    assert files(folder) == [NAME]


def send_names(ask, names: object) -> tuple[int, object]:
    status, answer = ask("PUT", "/rides/names", json.dumps(names).encode())
    return status, json.loads(answer)


def test_a_name_can_come_after_its_ride(ask, folder: Path, ride: bytes) -> None:
    ask("PUT", f"/rides/{NAME}", ride)
    assert send_names(ask, {NAME: "Café loop"}) == (200, {"names": {NAME: "Café loop"}})
    # Python on Windows doesn't read files as UTF-8 by itself, so the file is plain ASCII.
    assert json.loads((folder / "names.json").read_text(encoding="ascii")) == {NAME: "Café loop"}
    assert (folder / NAME).read_bytes() == ride
    assert files(folder) == [NAME, "names.json"]
    assert json.loads(ask("GET", "/rides/")[1])["rides"] == [NAME]


def test_a_new_name_replaces_only_the_old_one_for_its_ride(ask) -> None:
    send_names(ask, {NAME: "Lake loop", LATER: "To work"})
    assert send_names(ask, {NAME: "Long lake loop"}) == (200, {"names": {NAME: "Long lake loop", LATER: "To work"}})


def test_an_app_without_names_clears_none(ask, folder: Path) -> None:
    """After a reinstall the phone has none."""
    send_names(ask, {NAME: "Lake loop"})
    assert send_names(ask, {}) == (200, {"names": {NAME: "Lake loop"}})
    assert json.loads((folder / "names.json").read_bytes()) == {NAME: "Lake loop"}


@pytest.mark.parametrize(
    "body",
    [b"", b"{", b"\xff", b"[]", b"null", b'{"notes.txt": "Lake loop"}', f'{{"{NAME}": 5}}'.encode(), f'{{"{NAME}": null}}'.encode()],
)
def test_anything_but_names_is_refused(ask, folder: Path, body: bytes) -> None:
    send_names(ask, {LATER: "To work"})
    before = (folder / "names.json").read_bytes()
    assert ask("PUT", "/rides/names", body)[0] == 422
    assert ask("PUT", "/rides/names", b" " * (receive_rides.MAX_NAMES_BYTES + 1))[0] == 413
    assert (folder / "names.json").read_bytes() == before
    assert files(folder) == ["names.json"]


def test_a_damaged_names_file_is_left_alone(ask, folder: Path) -> None:
    (folder / "names.json").write_bytes(b'{"half of')
    assert send_names(ask, {NAME: "Lake loop"})[0] == 500
    assert (folder / "names.json").read_bytes() == b'{"half of'


def test_names_that_dont_save_leave_the_old_ones(ask, folder: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    def fail(_: int) -> None:
        raise OSError("the disk is gone")

    send_names(ask, {NAME: "Lake loop"})
    monkeypatch.setattr(receive_rides.os, "fsync", fail)
    assert send_names(ask, {NAME: "To work"})[0] == 500
    assert json.loads((folder / "names.json").read_bytes()) == {NAME: "Lake loop"}
    assert files(folder) == ["names.json"]


def test_the_map_is_sent_as_it_is_now(ask, receiver: receive_rides.Receiver, tmp_path: Path) -> None:
    receiver.map_file = tmp_path / "map.sqlite"
    for content in (b"the first map", b"a newer one"):
        receiver.map_file.write_bytes(content)
        assert json.loads(ask("GET", "/rides/")[1])["map"] == hashlib.sha256(content).hexdigest()
        assert ask("GET", "/rides/map") == (200, content)
        assert ask("GET", "/map") == (200, content)


def test_a_missing_map_never_stops_the_rides(ask, receiver: receive_rides.Receiver, ride: bytes, tmp_path: Path) -> None:
    receiver.map_file = tmp_path / "nowhere.sqlite"
    assert ask("GET", "/rides/map")[0] == 404
    assert ask("PUT", f"/rides/{NAME}", ride)[0] == 201
    assert json.loads(ask("GET", "/rides/")[1]) == {"rides": [NAME], "map": None, "size": len(ride)}


@pytest.mark.parametrize("method", ["DELETE", "POST", "PATCH", "MOVE"])
def test_nothing_else_can_be_asked(ask, folder: Path, ride: bytes, method: str) -> None:
    ask("PUT", f"/rides/{NAME}", ride)
    assert ask(method, f"/rides/{NAME}")[0] == 501
    assert ask("GET", f"/rides/{NAME}")[0] == 404
    assert (folder / NAME).read_bytes() == ride


@pytest.mark.parametrize("login", [None, "", "someone@example.com", "you@example.com.evil", "you@example.com, someone@example.com"])
def test_anyone_else_is_refused(
    ask, receiver: receive_rides.Receiver, folder: Path, ride: bytes, tmp_path: Path, login: str | None
) -> None:
    (folder / LATER).write_bytes(ride)
    receiver.map_file = tmp_path / "map.sqlite"
    receiver.map_file.write_bytes(b"where you live")
    assert ask("PUT", f"/rides/{NAME}", ride, login=login)[0] == 403
    assert ask("PUT", "/rides/names", b"{}", login=login)[0] == 403
    status, answer = ask("GET", "/rides/", login=login)
    assert status == 403
    assert b"BikeLogger-" not in answer
    status, answer = ask("GET", "/rides/map", login=login)
    assert status == 403
    assert b"where you live" not in answer
    assert files(folder) == [LATER]


def test_it_listens_on_this_computer_only(receiver: receive_rides.Receiver) -> None:
    assert receiver.server_address[0] == "127.0.0.1"


def test_a_refusal_is_heard_even_when_the_ride_is_large(ask, folder: Path) -> None:
    status, answer = ask("PUT", f"/rides/{NAME}", b"x" * (8 * 1024 * 1024), login="someone@example.com")
    assert (status, json.loads(answer)) == (403, {"error": "this computer doesn't know you"})
    assert files(folder) == []


@pytest.mark.parametrize(
    "name",
    [
        "../notes.txt",
        "..%2Fnotes.txt",
        f"../{NAME}",
        f"sub/{NAME}",
        f"..\\{NAME}",
        f"C:{NAME}",
        f"{NAME}?x=1",
        f"{NAME}.exe",
        f"{NAME}%00",
        f"{NAME}:stream",
        "BikeLogger-2027-01-05.sqlite",
        "BikeLogger-2027-02-30T181502Z.sqlite",
        "BikeLogger-2027-01-05T251502Z.sqlite",
        "",
    ],
)
def test_any_other_name_is_refused(ask, ride: bytes, tmp_path: Path, name: str) -> None:
    before = set(tmp_path.rglob("*"))
    assert ask("PUT", f"/rides/{name}", ride)[0] == 400
    assert set(tmp_path.rglob("*")) == before


def test_files_that_arent_one_whole_ride_are_refused(ask, folder: Path, ride: bytes, tmp_path: Path) -> None:
    damaged = bytearray(ride)
    damaged[8192:12288] = b"\xff" * 4096
    other_app = sqlite3.connect(tmp_path / "other-app.sqlite")
    other_app.execute("CREATE TABLE workout (id INTEGER PRIMARY KEY)")
    other_app.close()
    bad = {
        "nothing": b"",
        "text": b"t_ms,accel_x\n1000,0.1\n",
        "another app's": (tmp_path / "other-app.sqlite").read_bytes(),
        "half of one": ride[: len(ride) // 2],
        "damaged inside": bytes(damaged),
        "readings of a ride that isn't there": make_ride(tmp_path / "keys.sqlite", broken_key=True),
        "no ride": make_ride(tmp_path / "none.sqlite", rides=0, broken_key=False),
        "two rides": make_ride(tmp_path / "two.sqlite", rides=2),
        "a ride that is still open": make_ride(tmp_path / "open.sqlite", end=None),
    }
    for what, body in bad.items():
        assert ask("PUT", f"/rides/{NAME}", body)[0] == 422, what
        assert files(folder) == [], what


def test_a_connection_that_drops_leaves_no_partial_file(receiver: receive_rides.Receiver, folder: Path, ride: bytes) -> None:
    with socket.create_connection(receiver.server_address, timeout=10) as phone:
        head = f"PUT /rides/{NAME} HTTP/1.1\r\nHost: x\r\nTailscale-User-Login: {YOU}\r\nContent-Length: {len(ride)}\r\n\r\n"
        phone.sendall(head.encode() + ride[:1000])
        phone.shutdown(socket.SHUT_WR)
        assert b" 400 " in phone.recv(1000).split(b"\r\n")[0]
    assert files(folder) == []


def test_a_ride_over_the_limit_is_refused_before_its_read(receiver: receive_rides.Receiver, folder: Path) -> None:
    with socket.create_connection(receiver.server_address, timeout=10) as phone:
        length = receive_rides.MAX_BYTES + 1
        phone.sendall(f"PUT /rides/{NAME} HTTP/1.1\r\nHost: x\r\nTailscale-User-Login: {YOU}\r\nContent-Length: {length}\r\n\r\n".encode())
        assert b" 413 " in phone.recv(1000).split(b"\r\n")[0]
    assert files(folder) == []


def test_a_ride_without_a_size_is_refused(ask, folder: Path) -> None:
    assert ask("PUT", f"/rides/{NAME}", headers={"Transfer-Encoding": "chunked"})[0] == 411
    assert files(folder) == []


def test_a_nearly_full_disk_is_left_alone(ask, folder: Path, ride: bytes, monkeypatch: pytest.MonkeyPatch) -> None:
    usage = receive_rides.shutil.disk_usage(folder)._replace(free=receive_rides.KEEP_FREE_BYTES)
    monkeypatch.setattr(receive_rides.shutil, "disk_usage", lambda _: usage)
    assert ask("PUT", f"/rides/{NAME}", ride)[0] == 507
    assert files(folder) == []


def test_a_write_that_fails_leaves_nothing_and_says_so(ask, folder: Path, ride: bytes, monkeypatch: pytest.MonkeyPatch) -> None:
    def fail(_: int) -> None:
        raise OSError("the disk is gone")

    monkeypatch.setattr(receive_rides.os, "fsync", fail)
    assert ask("PUT", f"/rides/{NAME}", ride)[0] == 500
    assert files(folder) == []


def test_starting_clears_drafts_and_nothing_else(folder: Path, ride: bytes) -> None:
    (folder / f"{receive_rides.DRAFT_PREFIX}abc").write_bytes(b"half")
    (folder / NAME).write_bytes(ride)
    (folder / "notes.txt").write_text("mine")
    receive_rides.Rides(folder)
    assert files(folder) == [NAME, "notes.txt"]


def test_a_missing_folder_or_a_taken_port_stops_it(receiver: receive_rides.Receiver, folder: Path, capsys: pytest.CaptureFixture[str]) -> None:
    assert receive_rides.main([str(folder / "nowhere"), "--login", YOU]) == 2
    assert "no such folder" in capsys.readouterr().out
    assert receive_rides.main([str(folder), "--login", YOU, "--port", str(receiver.server_address[1])]) == 2
    assert "already running" in capsys.readouterr().out


def test_it_runs_as_a_program(folder: Path, ride: bytes) -> None:
    program = subprocess.Popen(
        [sys.executable, "-I", receive_rides.__file__, str(folder), "--login", YOU, "--port", "0"],
        stdout=subprocess.PIPE,
        text=True,
    )
    try:
        port = int(re.search(r":(\d+)$", program.stdout.readline().strip()).group(1))
        connection = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        connection.request("PUT", f"/rides/{NAME}", body=ride, headers={"Tailscale-User-Login": YOU})
        assert connection.getresponse().status == 201
        connection.close()
        assert program.stdout.readline().strip() == f"saved: {NAME}"
    finally:
        program.terminate()
        program.wait(timeout=10)
        program.stdout.close()
    assert (folder / NAME).read_bytes() == ride
