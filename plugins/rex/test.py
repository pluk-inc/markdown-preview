#!/usr/bin/env python3
import _posixshmem
import base64
import json
import mmap
import os
import plistlib
import re
import select
import socket
import struct
import subprocess
import sys
import tempfile
import time

PROGRAM = os.path.abspath(sys.argv[1])
SAMPLES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../samples")
BLOCK = "block:test"
LIMIT = 10


class Rex:
    def __init__(self, folder):
        self.endpoint = os.path.join(folder, "s")
        self.listener = socket.socket(socket.AF_UNIX)
        self.listener.bind(self.endpoint)
        self.listener.listen(4)
        self.listener.settimeout(LIMIT)
        plugin_in, self.to_plugin = os.pipe()
        self.from_plugin, plugin_out = os.pipe()
        self.opened = os.path.join(folder, "opened")
        os.chmod(write(folder, "rex", f'#!/bin/sh\ncase "$*" in *refused*) exit 1; esac\necho "$REX_BLOCK $*" >> {self.opened}\n'), 0o755)
        environment = dict(os.environ, REX_PLUGIN_PIPES=f"{plugin_in},{plugin_out}", REX_BIN_DIR=folder)
        self.process = subprocess.Popen([PROGRAM, "--rex-plugin"], env=environment, pass_fds=(plugin_in, plugin_out))
        os.close(plugin_in)
        os.close(plugin_out)
        self.lines = b""
        self.last = 0

    def started(self, words):
        end = time.monotonic() + LIMIT
        while not os.path.exists(self.opened) or not os.path.getsize(self.opened):
            assert time.monotonic() < end, f"the block did not run rex {words}"
            time.sleep(0.02)
        with open(self.opened) as file:
            assert file.read() == f"{BLOCK} {words}\n"
        os.remove(self.opened)

    def send(self, **message):
        os.write(self.to_plugin, json.dumps(message).encode() + b"\n")

    def read(self):
        while b"\n" not in self.lines:
            ready, _, _ = select.select([self.from_plugin], [], [], LIMIT)
            assert ready, "the plugin gave no answer"
            part = os.read(self.from_plugin, 65536)
            assert part, "the plugin ended"
            self.lines += part
        line, self.lines = self.lines.split(b"\n", 1)
        return json.loads(line)

    def ask(self, kind, **fields):
        self.last += 1
        self.send(type=kind, id=self.last, block_id=BLOCK, **fields)
        answer = self.read()
        assert answer["type"] == "reply" and answer["id"] == self.last, answer
        return answer

    def show(self, path):
        args = {"items": [{"kind": "file", "path": path}], "index": 0}
        assert self.ask("block.call", method="open", args=args)["result"] == {}

    def open_page(self):
        token = os.urandom(16)
        size = {"columns": 80, "rows": 30, "cell_width": 16, "cell_height": 32}
        text = base64.urlsafe_b64encode(token).decode().rstrip("=")
        assert "error" not in self.ask("terminal.open", stream_id=1, token=text, size=size, env=[])
        page, _ = self.listener.accept()
        return Page(page, token)


class Page:
    def __init__(self, link, token):
        self.link = link
        self.seen = self.commands = b""
        self.until(lambda seen: len(seen) >= 17, "the header")
        assert self.seen[:17] == b"\x01" + token, "the header has another token"
        self.seen = self.seen[17:]
        self.until(lambda seen: b"\x1b[c" in seen, "the question for the colors")
        self.answer_colors(b"\xff")

    def answer_colors(self, level):
        self.color = level * 4
        name = level.hex().encode() * 2
        name = b"rgb:" + b"/".join([name] * 3)
        self.type(b"\x1b]11;" + name[:9])
        self.type(name[9:] + b"\x1b\\" + b"".join(b"\x1b]4;%d;rgb:0000/0000/ffff\x07" % entry for entry in range(1, 7)) + b"\x1b[?62c")

    def until(self, done, what):
        end = time.monotonic() + LIMIT
        while not done(self.seen):
            left = end - time.monotonic()
            assert left > 0, f"the page did not send {what}"
            self.link.settimeout(left)
            part = self.link.recv(65536)
            assert part, f"the page ended before {what}"
            self.seen += part
            self.take_pictures(part)

    def take_pictures(self, part):
        self.commands += part
        sent = re.compile(rb"\x1b_Ga=t,[^;]*s=(\d+),v=(\d+),S=(\d+),i=(\d+);([^\x1b]*)\x1b\\")
        for found in sent.finditer(self.commands):
            width, height, size, image = (int(number) for number in found.groups()[:4])
            name = base64.b64decode(found[5]).decode()
            memory = _posixshmem.shm_open(name, os.O_RDONLY, 0)
            _posixshmem.shm_unlink(name)
            with mmap.mmap(memory, size, prot=mmap.PROT_READ) as pixels:
                assert size == width * height * 4, "the picture has another size"
                if image >= 201 << 24 or image in (18, 19):
                    assert pixels[3] == 255, "the picture lets the page through"
                else:
                    assert image != 16 or pixels[3] > 0, "the selection does not show"
                    assert pixels[3] < 255 if image < 64 else pixels[:3] == self.color[:3], "the picture is not a page"
            os.close(memory)
            self.commands = self.commands[found.end():] if found.end() <= len(self.commands) else b""
            return self.take_pictures(b"")
        self.commands = self.commands[-4096:]

    def frame(self, kind, payload):
        self.link.sendall(struct.pack(">BI", kind, len(payload)) + payload)

    def type(self, keys):
        self.frame(1, keys)

    def click(self, column, row):
        place = f"{column};{row}".encode()
        self.type(b"\x1b[<35;" + place + b"M\x1b[<0;" + place + b"M\x1b[<0;" + place + b"m")

    def find_cell(self, wanted):
        self.seen = b""
        for column in range(2, 40):
            self.type(f"\x1b[<35;{column};3M".encode())
            time.sleep(0.03)
        self.until(lambda seen: any(wanted(int(n)) for n in re.findall(rb"example\.com/(\d+)\x1b", seen)), "the cell")
        self.seen = b""

    def rest(self):
        while select.select([self.link], [], [], 0.05)[0]:
            known = len(self.seen)
            self.until(lambda seen: len(seen) > known, "the output")

    def find_note(self, text):
        for row in range(1, 8):
            for column in range(2, 32):
                self.type(f"\x1b[<35;{column};{row}M".encode())
                self.rest()
                if text not in self.seen:
                    continue
                self.type(b"\x1b[<35;59;19M")
                self.rest()
                self.seen = b""
                self.type(f"\x1b[<35;{column};{row}M".encode())
                self.rest()
                if text in self.seen:
                    return row, column
        raise AssertionError("no footnote")

    def click_until(self, done):
        for row in range(2, 8):
            for column in range(2, 32):
                self.type(f"\x1b[<0;{column};{row}M\x1b[<0;{column};{row}m".encode())
                self.rest()
                if done():
                    return
        raise AssertionError("no click did it")

    def status(self, pattern):
        self.until(lambda seen: re.search(pattern, seen), pattern)
        for text in re.findall(rb"\x1b\]52;c;([^\x1b]+)\x1b", self.seen):
            self.copied = base64.b64decode(text).decode()
        self.seen = b""


def write(folder, name, text):
    path = os.path.join(folder, name)
    with open(path, "w") as file:
        file.write(text)
    return path


def main():
    with tempfile.TemporaryDirectory(dir="/tmp") as folder:
        rex = Rex(folder)
        rex.send(type="hello", api_revision=77, data_endpoint=rex.endpoint, state_dir=os.path.join(folder, "state"))
        welcome = rex.read()
        assert welcome["type"] == "welcome" and welcome["api_revision"] == 77, welcome
        assert welcome["creators"][0]["flavors"][0]["open"] == [{"types": ["text/markdown"]}], welcome

        rex.ask("block.create", flavor="page", options={"path": os.path.join(SAMPLES, "full.md")})
        page = rex.open_page()
        page.until(lambda seen: re.search(rb"\x1b_Ga=t,[^;]*t=s,s=1280,", seen), "a picture as wide as the pane")
        page.status(rb" full\.md\x1b[^H]*H0%")
        for first, second, place in ((b"\x1b", b"[<65;5;5M", b"32"), (b"\x1b[", b"B", b"128"), (b"\x1b]11;rgb:ff", b"ff/ffff/ffff\x1b\\j", b"224")):
            page.type(first)
            time.sleep(0.01)
            page.type(second)
            page.status(rb",p=1,x=0,y=" + place + rb",w=1280")
        page.type(b"\x1b[<65;5;5M" * 20)
        page.status(rb" full\.md\x1b[^H]*H[1-9][0-9]*%")
        for _ in range(40):
            page.type(b"\x1b[<65;5;5M" * 100)
        page.status(rb" full\.md\x1b[^H]*H100%")
        page.type(b"\x1b")
        time.sleep(0.2)
        page.type(b"g")
        page.status(rb" full\.md\x1b[^H]*H0%")
        page.type(b"G")
        page.status(rb" full\.md\x1b[^H]*H100%")
        page.type(b"\x1b[<64;5;5M" * 40)
        page.status(rb" full\.md\x1b[^H]*H[1-9][0-9]%")
        page.type(b"\x1b[?997;1n")
        page.until(lambda seen: b"\x1b[c" in seen, "the question for the new colors")
        page.seen = b""
        page.answer_colors(b"\x20")
        page.until(lambda seen: re.search(rb"\x1b_Ga=t,[^;]*t=s,s=1280,", seen), "a page with the new colors")
        page.status(rb" full\.md\x1b[^H]*H[1-9][0-9]%")
        page.frame(2, struct.pack(">4I", 60, 20, 16, 32))
        page.until(lambda seen: re.search(rb"\x1b_Ga=t,[^;]*t=s,s=960,", seen), "pictures for the new width")

        rex.show(os.path.join(SAMPLES, "codeblocks.md"))
        page.status(rb" codeblocks\.md\x1b[^H]*H0%")
        assert rex.ask("block.call", method="open", args={"items": [{"kind": "directory"}]})["result"] == {"declined": True}

        copy = write(folder, "copy.md", "one line\n")
        rex.show(copy)
        page.status(rb" copy\.md\x1b[^H]*H100%")
        time.sleep(0.1)
        write(folder, "copy.md", "a paragraph\n\n" * 200)
        page.status(rb" copy\.md\x1b[^H]*H0%")

        words = "word " * 120
        write(folder, "red.svg", '<svg xmlns="http://www.w3.org/2000/svg" width="900" height="300"><rect width="900" height="300" fill="red"/></svg>')
        rex.show(write(folder, "picture.md", "![red](red.svg)\n"))
        page.status(rb" picture\.md\x1b")
        page.type(b"\x1b[<35;30;3M")
        page.status(rb"\x1b\]22;pointer.* red\.svg\x1b")

        rex.show(write(folder, "code.md", "```sh\nbrew install x\necho two\n```\n"))
        page.status(rb" code\.md\x1b")
        page.type(b"\x1b[<35;30;3M")
        page.until(lambda seen: re.search(rb"a=p,[^;]*i=26,", seen), "the copy button")
        row, column = (int(n) for n in re.findall(rb"\x1b\[(\d+);(\d+)H\x1b_Ga=p,[^;]*i=26,", page.seen)[-1])
        for select in (b"", b"\x1b[<0;8;3M\x1b[<32;14;3M\x1b[<0;14;3m"):
            if select:
                page.type(select)
                page.status(rb"i=16,p=1,.* Copied\x1b")
                page.type(b"\x1b[<35;30;3M")
                page.status(rb" code\.md\x1b")
            page.copied = None
            page.click(column + 1, row)
            page.status(rb" Copied\x1b")
            assert page.copied == "brew install x\necho two", repr(page.copied)
        page.type(b"\x1b[<35;30;18M")
        page.status(rb"a=d,d=i,q=2,i=26\x1b")

        rex.show(write(folder, "diagram.md", "```mermaid\nflowchart LR\n  A --> B\n```\n"))
        page.status(rb" diagram\.md\x1b")
        page.seen = b""
        page.type(b"\x1b[<35;10;3M")
        page.until(lambda seen: re.search(rb"a=p,[^;]*i=26,", seen), "the button of the diagram")

        rex.show(write(folder, "find.md", "one word\n\n" + "text\n\n" * 200 + "a Word and a word\n"))
        page.status(rb" find\.md\x1b")
        page.type(b"/")
        page.status(rb"Find: ")
        page.type(b"wor")
        page.status(rb"Find: wor[^\x1b]* 1 of 3")
        page.type(b"d\r")
        page.status(rb"Find: word[^\x1b]* 2 of 3.*9\d%")
        page.type(b"\x1b[A")
        page.status(rb"Find: word[^\x1b]* 1 of 3.*H0%")
        page.type(b"s")
        page.status(rb"Find: words[^\x1b]*not found")
        page.type(b"\x15\xe2\x82")
        time.sleep(0.05)
        page.type(b"\xac")
        page.status("Find: €".encode())
        page.type(b"\x1b")
        page.status(rb" find\.md\x1b")

        write(folder, "moving.svg", '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect width="32" height="32" fill="#f00">'
              '<animate attributeName="x" values="0;32" keyTimes="0;1" calcMode="linear" dur="1s" repeatCount="indefinite"/></rect></svg>')
        rex.show(write(folder, "moving.md", "![](moving.svg)\n"))
        page.until(lambda seen: len(set(re.findall(rb"a=p,[^;]*z=0,i=(42\d{8}),", seen))) >= 3, "the moving picture")

        cells = "|" + "".join(f" [a cell {n}](https://example.com/{n}) |" for n in range(40)) + "\n"
        rex.show(write(folder, "wide.md", cells + "|" + "---|" * 40 + "\n" + cells + "\n```\n" + words + "\n```\n"))
        page.status(rb" wide\.md\x1b")
        page.find_cell(lambda number: number == 0)
        for side, button in (("right", 67), ("left", 66)):
            page.type(f"\x1b[<{button};8;3M".encode() * 200)
            page.status(rb"a=p,[^;]*z=0,i=33[7-9]\d+,p=1,x=(?!0,)\d+,")
            time.sleep(0.5)
            page.find_cell(lambda number: number > 14 if side == "right" else number == 0)

        part = "# A part, here\n\n" + "a paragraph\n\n" * 100
        write(folder, "other.mkdn", "a paragraph\n\n" * 100 + part)
        write(folder, "large.md", "a paragraph\n\n" * 90000 + part)
        for target, answer in (("large.md#a-part-here", rb" large\.md\x1b[^H]*H99%"),
                               ("https://example.com/a?b=c", rb"Opened https://example\.com/a\?b=c"),
                               ("https://refused.example", rb"Cannot open https://refused\.example"),
                               ("file:///etc/hosts", rb"Cannot open file:///etc/hosts"),
                               ("missing.md", rb"Cannot open missing\.md"),
                               ("#nowhere", rb"No such place: #nowhere"),
                               ("other.mkdn#a-part-here", rb" other\.mkdn\x1b[^H]*H[45][0-9]%")):
            rex.show(write(folder, "links.md", f"[{words}]({target})\n"))
            page.status(rb" links\.md\x1b")
            page.click(30, 3)
            page.status(answer)
            if target == "missing.md":
                page.status(rb" missing\.md\x1b")
        page.type(b"+")
        for _ in range(2):
            page.rest()
            rex.send(type="data.cancel", block_id=BLOCK, stream_id=1, cause="other")
            assert rex.read()["type"] == "data.closed"
            place, = (name for name in os.listdir(os.path.join(folder, "state")) if name.endswith(".place"))
            with open(os.path.join(folder, "state", place), "rb") as file:
                assert abs(plistlib.load(file)[3] - 1.1) < 0.001
            page = rex.open_page()
            page.status(rb" other\.mkdn\x1b[^H]*H[45][0-9]%")
        rex.show(os.path.join(folder, "links.md"))
        page.status(rb" links\.md\x1b")
        page.click(30, 3)
        page.status(rb" other\.mkdn\x1b[^H]*H[45][0-9]%")
        page.type(b"\x7f")
        page.status(rb" links\.md\x1b")
        rex.show(write(folder, "lost.md", f"[{words}](back.md)\n"))
        write(folder, "back.md", f"[{words}](#nowhere)\n")
        page.status(rb" lost\.md\x1b")
        page.click(30, 3)
        page.status(rb" back\.md\x1b")
        page.click(30, 3)
        page.status(rb"No such place: #nowhere")
        page.type(b"\x7f")
        page.status(rb" lost\.md\x1b")
        rex.started("open https://example.com/a?b=c")
        page.type(b"q")
        rex.started("block close " + BLOCK)

        rex.show(write(folder, "text.md", words + "\n"))
        page.status(rb" text\.md\x1b")
        for press in (b"\x1b[<0;30;3M\x1b[<0;45;3m", b"\x1b[<0;30;3M\x1b[<32;45;3M\x1b[<0;45;3m", b"y"):
            page.copied = None
            page.type(press)
            page.status(rb"\x1b_Ga=p,[^;]*i=16,p=1,.* Copied")
            assert page.copied and len(page.copied) > 5 and page.copied in words, page.copied
        page.type(b"\x1b[<0;30;3M\x1b[<32;45;3M\x1b")
        page.status(rb"i=16,p=1,.*a=d,d=i,q=2,i=16\x1b(?!.*i=16,p=1).* text\.md\x1b")
        page.type(b"\x1b[<0;45;3m")
        page.copied = None
        page.type(b"\x1b[<0;30;3M\x1b[<0;30;3m\x1b[<35;50;3M\x1b[<0;50;3M\x1b[<0;50;3m\x1b[<0;50;3M\x1b[<0;50;3m")
        page.status(rb"i=16,p=1,.* Copied")
        assert page.copied == "word", page.copied

        page.type(b"\x1b[<35;59;19M")
        rex.show(write(folder, "folds.md", "[^a] " * 200 + "\n\n> [!faq]- Closed\n> ## Inside\n>\n> needle\n\n" + "a paragraph\n\n" * 40 + "[^a]: The note.\n"))
        page.status(rb" folds\.md\x1b[^H]*H0%")
        page.type(b"/needle")
        page.status(rb"Find: needle.*   1 of 1")
        page.type(b"\x1b")
        page.status(rb" folds\.md\x1b")
        page.type(b"g")
        page.status(rb" folds\.md\x1b[^H]*H0%")
        row, column = page.find_note(b" The note.")
        page.type(b"\x1b[<0;%d;%dM\x1b[<0;%d;%dm" % (column, row, column, row))
        page.status(rb" folds\.md\x1b[^H]*H[1-9][0-9]*%")
        page.type(b"\x7f")
        page.status(rb"\x1b[^H]*H0%")

        rex.show(write(folder, "outline.md", "".join(f"# Part {n}\n\n" + "a paragraph\n\n" * 30 for n in range(4))))
        page.status(rb" outline\.md\x1b[^H]*H0%")
        page.type(b"o\x1b[B\x1b[B")
        page.status(rb" outline\.md\x1b[^H]*H5[0-9]%")
        page.type(b"\x1b")
        page.status(rb" outline\.md\x1b[^H]*H0%")
        page.type(b"oj\r")
        page.status(rb" outline\.md\x1b[^H]*H2[0-9]%")
        page.type(b"\x7f")
        page.status(rb" outline\.md\x1b[^H]*H0%")

        tasks = "".join(f"- [ ] task {n}\n" for n in range(12))
        rex.show(write(folder, "tasks.md", tasks))
        page.status(rb" tasks\.md\x1b")
        def checked():
            text = open(os.path.join(folder, "tasks.md")).read()
            assert text.replace("[x]", "[ ]") == tasks, text
            return [n for n, line in enumerate(text.splitlines()) if "[x]" in line]
        page.click_until(lambda: len(checked()) == 1)
        first = checked()
        page.click_until(lambda: checked() not in ([], first))
        assert first[0] <= 3 and first[0] < checked()[-1] <= first[0] + 2, (first, checked())

        long = write(folder, "long.md", "a paragraph of a large file \n\n".replace(" ", " word " * 20) * 2000 + "the end\n")
        rex.show(long)
        page.status(rb" long\.md  loading")
        rex.show(copy)
        page.status(rb" copy\.md\x1b[^H]*H0%")
        rex.show(long)
        page.status(rb" long\.md\x1b[^H]*H0%")
        rex.show(copy)
        page.status(rb" copy\.md\x1b[^H]*H0%")
        rex.show(long)
        page.status(rb" long\.md  loading")
        page.type(b"/the end")
        page.status(rb"Find: the end.*   1 of 1[^H]*H100%")
        page.type(b"\x1b")
        page.status(rb" long\.md\x1b")
        rex.show(copy)
        page.status(rb" copy\.md\x1b[^H]*H0%")
        rex.show(long)
        page.status(rb" long\.md  loading")
        page.type(b"G")
        page.status(rb" long\.md\x1b[^H]*H100%")

        rex.send(type="block.event", block_id=BLOCK, seq=7, event={"type": "session_view_changed"})
        assert rex.read() == {"type": "ack", "block_id": BLOCK, "seq": 7}

        rex.last += 1
        rex.send(type="block.close", id=rex.last, block_id=BLOCK)
        assert {rex.read()["type"], rex.read()["type"]} == {"data.closed", "reply"}
        rex.send(type="shutdown")
        assert rex.read()["type"] == "bye"
        assert rex.process.wait(LIMIT) == 0

        picture = os.path.join(folder, "page.png")
        subprocess.run([PROGRAM, "--png", picture, os.path.join(SAMPLES, "full.md")], check=True, timeout=60)
        with open(picture, "rb") as file:
            assert file.read(8) == b"\x89PNG\r\n\x1a\n"

        vector = '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200"><defs><rect id="a" width="200" height="200"/></defs>%s</svg>'
        drawn = []
        for shape in ('<use href="#a" fill="none"/>', '<use href="#a"/>'):
            write(folder, "vector.svg", vector % shape)
            subprocess.run([PROGRAM, "--png", picture, write(folder, "vector.md", "![](vector.svg)\n")], check=True, timeout=60)
            with open(picture, "rb") as file:
                drawn.append(file.read())
        assert drawn[0] != drawn[1], "an SVG that the core does not draw is empty"
    print("plugins/rex: ok")


main()
