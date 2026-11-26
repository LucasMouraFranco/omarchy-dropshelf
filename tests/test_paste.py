"""python3 -I tests/test_paste.py"""

import importlib.machinery
import importlib.util
import os
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "bin", "dropshelf-paste")
loader = importlib.machinery.SourceFileLoader("dropshelf_paste", SCRIPT)
spec = importlib.util.spec_from_loader("dropshelf_paste", loader)
dp = importlib.util.module_from_spec(spec)
loader.exec_module(dp)

passed = 0


def test(fn):
    global passed
    fn()
    passed += 1


@test
def uri_lists_give_files_and_links():
    text = "# comment\r\nfile:///home/u/a%20b.txt\r\nfile://localhost/tmp/x/\r\nhttps://omarchy.org\r\nfile://evil.host/etc/passwd\r\njavascript:alert(1)\r\n"
    files, links = dp.parse_uri_list(text)
    assert files == ["/home/u/a b.txt", "/tmp/x"], files
    assert links == ["https://omarchy.org"], links


@test
def gnome_copied_files_skip_the_verb():
    files, links = dp.parse_uri_list("copy\nfile:///tmp/one\nfile:///tmp/two")
    assert files == ["/tmp/one", "/tmp/two"] and links == []


@test
def unsafe_uris_are_dropped():
    assert dp.path_from_uri("file:///tmp/a%0Ab") is None
    assert dp.path_from_uri("file:///tmp/a%00b") is None
    assert dp.path_from_uri("http://x/y") is None
    assert dp.path_from_uri("file:///") is None


@test
def web_addresses():
    assert dp.is_web("https://a.b/c?d=1")
    assert not dp.is_web("https://a.b/c and more words")
    assert not dp.is_web("ftp://a.b")


@test
def text_that_names_real_files_is_those_files():
    with tempfile.TemporaryDirectory() as tmp:
        clips = os.path.join(tmp, "clips")
        real = os.path.join(tmp, "real file.txt")
        open(real, "w").write("x")
        assert dp.text_to_paths(clips, real + "\n") == [real]
        assert dp.text_to_paths(clips, "file://" + real.replace(" ", "%20")) == [real]
        assert dp.text_to_paths(clips, tmp + "/") == [tmp]
        assert not os.path.exists(clips), "no clip should be written for real paths"


@test
def other_text_becomes_a_clip_inside_the_clips_dir():
    with tempfile.TemporaryDirectory() as tmp:
        clips = os.path.join(tmp, "clips")
        out = dp.text_to_paths(clips, "hello <b>world</b>\n/does/not/exist")
        assert len(out) == 1 and out[0].startswith(clips + "/clip-") and out[0].endswith(".txt"), out
        assert open(out[0]).read() == "hello <b>world</b>\n/does/not/exist\n"
        link = dp.text_to_paths(clips, "https://omarchy.org")
        assert os.path.basename(link[0]).startswith("link-"), link
        assert dp.text_to_paths(clips, "   \n ") == []


@test
def saves_never_overwrite():
    with tempfile.TemporaryDirectory() as tmp:
        a = dp.save(tmp, "image", "png", b"1")
        b = dp.save(tmp, "image", "png", b"2")
        assert a != b and open(a, "rb").read() == b"1" and open(b, "rb").read() == b"2"
        assert os.path.dirname(a) == tmp
        assert oct(os.stat(a).st_mode & 0o777) == "0o600"


@test
def caps_reads():
    assert dp.read(["printf", "123456"], 3) is None
    assert dp.read(["printf", "123"], 3) == b"123"
    assert dp.read(["false"], 10) is None
    assert dp.read(["/nonexistent/binary"], 10) is None


@test
def refuses_a_relative_clips_dir():
    assert dp.main(["relative/dir"]) == 2


print("paste: %d passed" % passed)
