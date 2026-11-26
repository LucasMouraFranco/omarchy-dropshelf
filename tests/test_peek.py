"""python3 -I tests/test_peek.py"""

import importlib.machinery
import importlib.util
import os
import shutil
import struct
import tempfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "bin", "dropshelf-peek")
loader = importlib.machinery.SourceFileLoader("dropshelf_peek", SCRIPT)
spec = importlib.util.spec_from_loader("dropshelf_peek", loader)
dp = importlib.util.module_from_spec(spec)
loader.exec_module(dp)

passed = 0
tmp = tempfile.mkdtemp(prefix="dropshelf-peek-")


def test(fn):
    global passed
    fn()
    passed += 1


def write(name, data):
    path = os.path.join(tmp, name)
    with open(path, "wb") as f:
        f.write(data)
    return path


@test
def refuses_relative_paths():
    assert "error" in dp.describe("relative/x")
    assert "error" in dp.describe("/a\0b")


@test
def missing_files_say_so():
    info = dp.describe(os.path.join(tmp, "nope"))
    assert info["exists"] is False and info["dir"] is False


@test
def text_files_come_back_as_text():
    path = write("notes.md", "# Hi\nção ✓\n".encode("utf-8"))
    info = dp.describe(path)
    assert info["exists"] and not info["dir"]
    assert info["text"] == "# Hi\nção ✓\n", info
    assert info["truncated"] is False


@test
def text_without_an_extension_is_sniffed():
    info = dp.describe(write("README", b"plain words\n"))
    assert info["text"] == "plain words\n"


@test
def long_text_is_cut_at_a_line():
    line = b"x" * 99 + b"\n"
    path = write("big.log", line * 2000)
    info = dp.describe(path)
    assert info["truncated"] is True
    assert len(info["text"]) <= dp.MAX_TEXT
    assert info["text"].endswith("\n")
    assert info["size"] == 200000


@test
def binary_files_get_no_text():
    info = dp.describe(write("blob.bin", b"\x00\x01\x02\xff" * 100))
    assert "text" not in info, info
    # Even where file(1) calls it text/plain.
    info = dp.describe(write("nul.txt", b"abc\x00def\n"))
    assert "text" not in info, info


@test
def images_are_not_read():
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(b"\x00\xff\x00\x00")) + chunk(b"IEND", b""))
    info = dp.describe(write("pic.png", png))
    assert info["mime"].startswith("image/"), info
    assert "text" not in info


@test
def folders_list_their_entries_folders_first():
    d = os.path.join(tmp, "folder")
    os.mkdir(d)
    os.mkdir(os.path.join(d, "zeta"))
    for name in ("b.txt", "A.txt"):
        open(os.path.join(d, name), "w").close()
    info = dp.describe(d)
    assert info["dir"] is True and info["total"] == 3
    assert [e["name"] for e in info["entries"]] == ["zeta", "A.txt", "b.txt"], info
    assert info["entries"][0]["dir"] is True


@test
def utf8_cut_mid_character_still_counts_as_text():
    assert dp.looks_textual("aé".encode("utf-8")[:-1])
    assert not dp.looks_textual(b"\xff\xfe\xfa\xfb more")


@test
def main_needs_exactly_one_path():
    assert dp.main([]) == 2
    assert dp.main(["--", "/a", "/b"]) == 2


shutil.rmtree(tmp, ignore_errors=True)
print("peek: %d passed" % passed)
