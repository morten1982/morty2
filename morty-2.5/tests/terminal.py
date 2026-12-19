"""Integration tests for Morty. Only operate inside private temporary folders."""
import os
from pathlib import Path
import pty
import resource
import select
import shutil
import signal
import subprocess
import tempfile
import termios
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
LUA = os.getenv("LUA", "lua5.4")
Q, S, C, O, N, X, V, Z, Y = (bytes([b]) for b in (17, 19, 3, 15, 14, 24, 22, 26, 25))
UP, DOWN, RIGHT, LEFT = (b"\x1b[" + bytes([b]) for b in b"ABCD")
HOME, END, DEL, MARK = b"\x1b[H", b"\x1b[F", b"\x1b[3~", b"\x1b[1;2C"
PREV, NEXT = b"\x1b[1;5C", b"\x1b[1;5D"
F5, F7, F8 = b"\x1b[15~", b"\x1b[18~", b"\x1b[19~"


class Editor(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.out = self.root / "out"
        self.master, self.slave = pty.openpty()
        self.addCleanup(os.close, self.master)
        self.addCleanup(os.close, self.slave)
        self.original = termios.tcgetattr(self.slave)
        self.log = b""

    def start(self, *args, ready=True, limited=False, entry="morty.lua"):
        termios.tcsetwinsize(self.slave, (16, 40))
        self.limits = resource.getrlimit(resource.RLIMIT_FSIZE)

        def restrict_output():
            signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
            resource.setrlimit(resource.RLIMIT_FSIZE, (6, self.limits[1]))

        self.proc = subprocess.Popen(
            [LUA, ROOT / entry, *args], cwd=self.root, stdin=self.slave,
            stdout=self.slave, stderr=self.slave,
            preexec_fn=restrict_output if limited else None)
        self.addCleanup(self.stop)
        if ready:
            self.expect(b"[1 / 1]")

    def stop(self):
        if self.proc.poll() is None:
            self.proc.kill()
            self.proc.wait()

    def send(self, keys):
        self.log = b""
        self.assertEqual(os.write(self.master, keys), len(keys))

    def wait(self, condition):
        until = time.monotonic() + 5
        while not condition():
            if time.monotonic() > until:
                self.fail(f"timeout, exit={self.proc.poll()}, output={self.log[-600:]!r}")
            if select.select([self.master], [], [], 0.02)[0]:
                self.log += os.read(self.master, 65536)

    def expect(self, marker):
        self.wait(lambda: marker in self.log)

    def finish(self, keys=b"", code=0):
        if keys:
            self.send(keys)
        self.wait(lambda: self.proc.poll() is not None)
        self.assertEqual(self.proc.returncode, code, self.log[-600:])
        self.assertEqual(termios.tcgetattr(self.slave), self.original)

    def test_find_forward_backward_wrap_and_colors(self):
        self.out.write_bytes(b"cat cat\r\ndog\ncat")
        self.start("out")
        self.send(b"\x06cat\r")
        self.expect(b"Find 1/3")
        self.assertIn(b"\x1b[46m\x1b[30mcat", self.log)
        self.assertIn(b"\x1b[43m\x1b[30mcat", self.log)
        for key, position in [(b"\x1bOR", b"[1 / 5] Find 2/3"),
                              (b"\x1b[13~", b"[3 / 1] Find 3/3"),
                              (b"\x1bOR", b"[1 / 1] Find 1/3"),
                              (b"\x1b[1;2R", b"[3 / 1] Find 3/3"),
                              (b"\x1b[13;2~", b"[1 / 5] Find 2/3"),
                              (b"\x1b[[C", b"[3 / 1] Find 3/3"),
                              (b"\x1b[28~", b"[1 / 5] Find 2/3")]:
            self.send(key)
            self.expect(position)
        self.finish(Q)  # searching doesn't make a clean buffer modified
        self.assertEqual(self.out.read_bytes(), b"cat cat\r\ndog\ncat")

    def test_find_literal_and_case_sensitive(self):
        self.out.write_bytes(b"a.* A.* a.* axx")
        self.start("out")
        self.send(b"\x06a.*\r")
        self.expect(b"Find 1/2")
        self.send(b"\x1bOR")
        self.expect(b"[1 / 9] Find 2/2")
        self.send(b"\x06absent\r")
        self.expect(b"No matches")
        self.finish(Q)
        self.assertEqual(self.out.read_bytes(), b"a.* A.* a.* axx")

    def test_find_prompt_cancel_clear_backspace(self):
        self.out.write_bytes(b"abc abc")
        self.start("out")
        self.send(b"\x06wrong\x15abcd\x7f\r")
        self.expect(b"Find 1/2")
        self.send(b"\x06bad" + C)
        self.expect(b"Find 1/2")
        self.send(b"\x1bOR")
        self.expect(b"[1 / 5] Find 2/2")
        self.send(b"\x06\r")
        self.expect(b"[1 / 5] - [")
        self.finish(Q)

    def test_find_is_per_tab_and_updates_after_edit(self):
        self.out.write_bytes(b"cat cat")
        self.start("out")
        self.send(b"\x06cat\r\x1bOR")
        self.expect(b"[1 / 5] Find 2/2")
        self.send(N + b"dog" + HOME + b"\x06dog\r")
        self.expect(b"Find 1/1")
        self.send(PREV)
        self.expect(b"[1 / 5] Find 2/2")
        self.send(DEL)
        self.expect(b"Find -/1")
        self.send(Z)
        self.expect(b"Find 2/2")
        self.send(NEXT)
        self.expect(b"Find 1/1")
        self.finish(Q + Q + Q)

    def test_resize_during_find_and_replace_prompts(self):
        self.out.write_bytes(b"cat cat")
        self.start("out")
        self.send(b"\x06ca")
        self.expect(b"Find: ca")
        self.log = b""
        termios.tcsetwinsize(self.slave, (22, 65))
        self.proc.send_signal(signal.SIGWINCH)
        self.expect(b"Find: ca")
        self.send(b"t\r")
        self.expect(b"Find 1/2")
        self.send(b"\x12cat\rdog\r")
        self.expect(b"Ctrl+A: all")
        self.log = b""
        termios.tcsetwinsize(self.slave, (15, 50))
        self.proc.send_signal(signal.SIGWINCH)
        self.expect(b"Ctrl+A: all")
        self.send(b"\x01")
        self.expect(b"Replaced 2")
        self.finish(S + Q)
        self.assertEqual(self.out.read_bytes(), b"dog dog")

    def test_find_across_scrolled_rows_and_long_lines(self):
        self.out.write_bytes(b"first\n" + b"line\n" * 25 + b"x" * 80 + b"target")
        self.start("out")
        self.send(b"\x06target\r")
        self.expect(b"[27 / 81] Find 1/1")
        self.assertIn(b"\x1b[46m\x1b[30mtarget", self.log)
        self.finish(Q)

    def test_replace_all_literal_preserves_tabs_and_line_endings(self):
        self.out.write_bytes(b"a.*\t a.*\r\n\xc3\xa4a.*\nA.*\na.*")
        self.start("out")
        self.send(b"\x12a.*\r%a.*\r")
        self.expect(b"Ctrl+A: all")
        self.send(b"\x01")
        self.expect(b"Replaced 4")
        self.finish(S + Q)
        self.assertEqual(self.out.read_bytes(), b"%a.*\t %a.*\r\n\xc3\xa4%a.*\nA.*\n%a.*")

    def test_replace_all_undo_redo_is_one_edit(self):
        original = b"x x\r\nx\n"
        self.out.write_bytes(original)
        self.start("out")
        self.send(b"\x12x\rxx\r\x01")
        self.expect(b"Replaced 3")
        self.send(Z)
        self.expect(b"Find 1/3")
        self.send(Y)
        self.expect(b"Find -/6")
        self.finish(S + Q)
        self.assertEqual(self.out.read_bytes(), b"xx xx\r\nxx\n")

    def test_replace_one_skip_and_delete(self):
        self.out.write_bytes(b"cat cat cat")
        self.start("out")
        self.send(b"\x12cat\r\r")
        self.expect(b"Ctrl+A: all")
        self.send(b"\x1bOR")
        self.expect(b"[1 / 5] Find 2/3")
        self.send(b"\r")
        self.expect(b"[1 / 6] Find 2/2")
        self.finish(C + S + Q)
        self.assertEqual(self.out.read_bytes(), b"cat  cat")

    def test_replace_cancel_and_no_match_preserve_clean_file(self):
        self.out.write_bytes(b"abc abc")
        self.start("out")
        self.send(b"\x12abc\rwrong" + C)
        self.expect(b"[1 / 1]")
        self.send(b"\x12abc\rxyz\r" + C)
        self.expect(b"Find 1/2")
        self.send(b"\x12absent\rtext\r")
        self.expect(b"No matches")
        self.finish(Q)
        self.assertEqual(self.out.read_bytes(), b"abc abc")

    def test_replace_same_string_is_noop(self):
        self.out.write_bytes(b"abc abc")
        self.start("out")
        self.send(b"\x12abc\rabc\r\x01")
        self.expect(b"Replaced 0")
        self.finish(Q)
        self.assertEqual(self.out.read_bytes(), b"abc abc")

    def test_find_original_question_mark_not_unicode_placeholder(self):
        self.out.write_bytes("ä ? ä ?".encode())
        self.start("out")
        self.send(b"\x06?\r")
        self.expect(b"[1 / 3] Find 1/2")
        self.finish(Q)

    def test_find_unicode_graphemes_and_terminal_cells(self):
        self.out.write_text("ä 世 👩‍💻 ä\n世")
        self.start("out")
        self.send(b"\x06" + "世".encode() + b"\r")
        self.expect(b"[1 / 3] Find 1/2")
        self.assertIn(b"\x1b[46m\x1b[30m" + "世".encode(), self.log)
        self.send(b"\x1bOR")
        self.expect(b"[2 / 1] Find 2/2")
        self.send(b"\x06" + "👩‍💻".encode() + b"\r")
        self.expect(b"[1 / 6] Find 1/1")
        self.finish(Q)

    def test_find_does_not_match_part_of_grapheme(self):
        self.out.write_text("e\u0301 e 👩‍💻 👩")
        self.start("out")
        self.send(b"\x06e\r")
        self.expect(b"[1 / 3] Find 1/1")
        self.send(b"\x06" + "👩".encode() + b"\r")
        self.expect(b"[1 / 8] Find 1/1")
        self.finish(Q)

    def test_replace_unicode_with_bracketed_paste_and_undo(self):
        original = "Grüße 世 Grüßen\r\n👩‍💻 Grüße"
        self.out.write_bytes(original.encode())
        self.start("out")
        self.send(b"\x12\x1b[200~" + "Grüße".encode() + b"\x1b[201~\r" + "🎶".encode() + b"\r\x01")
        self.expect(b"Replaced 3")
        self.send(Z)
        self.expect(b"Find 1/3")
        self.send(Y)
        self.expect(b"No matches")
        self.finish(S + Q)
        self.assertEqual(self.out.read_bytes(), "🎶 世 🎶n\r\n👩‍💻 🎶".encode())

    def test_search_unicode_input_backspace_and_reject_multiline_paste(self):
        self.out.write_text("ä ä")
        self.start("out")
        self.send(b"\x06" + "ä👩‍💻".encode() + b"\x7f\x1b[200~a\nb\x1b[201~\r")
        self.expect(b"Find 1/2")
        self.finish(Q)

    def test_long_lines_no_phantom_spaces(self):
        self.start()
        self.finish(b"x" * 115 + LEFT * 39 + b"A" + END + b"B" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"x" * 76 + b"A" + b"x" * 39 + b"B\n")

    def test_eof_and_line_wrap(self):
        self.start()
        self.finish(b"a" * 38 + RIGHT + b"b" + RIGHT + b"c" + Q + S + b"out\r")
        self.assertEqual(self.out.read_bytes(), b"a" * 38 + b"bc\n")

    def test_cut_every_line_and_paste(self):
        self.start()
        self.finish(b"abc\rdef" + MARK + UP + MARK + X + V + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"abc\ndef\n")

    def test_paste_between_tabs(self):
        self.start()
        self.finish(b"copy" + MARK + C + N + V + S + b"out\r" + Q + Q + Q)
        self.assertEqual(self.out.read_bytes(), b"copy\n")

    def test_redo_survives_tab_switch(self):
        self.start()
        self.finish(b"ab" + Z + N + b"Z" + PREV + Y + S + b"out\r" + NEXT + Q + Q + Q)
        self.assertEqual(self.out.read_bytes(), b"ab\n")

    def test_undo_after_save_and_branch(self):
        self.out.write_bytes(b"abc\n")
        self.start("./out")
        self.finish(b"x" + S + Z + S + Y + Z + b"y" + S + Q)
        self.assertEqual(self.out.read_bytes(), b"yabc\n")

    def test_undo_to_saved_revision_is_clean(self):
        self.start()
        self.finish(b"test" + S + b"out\r!" + Z + Q)
        self.assertEqual(self.out.read_bytes(), b"test\n")

    def test_resize_preserves_unsaved_buffer_cursor_and_history(self):
        self.out.write_bytes(b"original\n")
        self.start("out")
        self.send(b"XYZ")
        self.expect(b"[1 / 4]")
        for size in [(9, 25), (30, 94)]:
            self.log = b""
            termios.tcsetwinsize(self.slave, size)
            self.proc.send_signal(signal.SIGWINCH)
            self.expect(b"\x1b[2J")
        self.send(Q)
        self.expect(b"Save File ?")
        self.finish(C + Z + b"1" + S + Q)
        self.assertEqual(self.out.read_bytes(), b"XY1original\n")

    def test_missing_file(self):
        self.start("missing", ready=False)
        self.finish(code=1)

    def test_binary_file(self):
        self.out.write_bytes(b"abc\n" * 1025 + b"\0")
        self.start("out", ready=False)
        self.finish(code=1)

    def test_open_error_keeps_other_tab(self):
        (self.root / "binary").write_bytes(b"\0")
        self.start()
        self.finish(b"keep" + O + DOWN + b"\r\r" + C + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"keep\n")

    def test_save_while_closing(self):
        self.start()
        self.finish(b"text" + Q + S + b"out\r")
        self.assertEqual(self.out.read_bytes(), b"text\n")

    def test_failed_save_can_be_retried(self):
        self.start()
        self.send(b"unsaved" + Q + S + b"missing/file\r")
        self.expect(b"Save failed")
        self.finish(b"\r" + Q + S + b"out\r")
        self.assertEqual(self.out.read_bytes(), b"unsaved\n")

    def test_overwrite_cancel(self):
        self.out.write_bytes(b"keep")
        self.start()
        self.finish(b"new" + S + b"out\r" + C + S + b"other\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"keep")
        self.assertEqual((self.root / "other").read_bytes(), b"new\n")

    def test_write_failure_does_not_truncate_original(self):
        # Linux sends SIGXFSZ when crossing the file size limit. Ignore it in
        # this child to make fwrite/fclose return the error just as on ENOSPC.
        self.out.write_bytes(b"old\n")
        self.start("out", limited=True)
        self.send(b"123456789" + Q + S)
        self.expect(b"Save failed")
        self.assertEqual(self.out.read_bytes(), b"old\n")
        self.assertEqual(list(self.root.glob(".morty-*")), [])
        resource.prlimit(self.proc.pid, resource.RLIMIT_FSIZE, self.limits)
        self.finish(b"\r" + Q + S)
        self.assertEqual(self.out.read_bytes(), b"123456789old\n")

    def test_reopening_modified_document_reuses_tab(self):
        self.out.write_bytes(b"original")
        self.start("out")
        self.finish(b"edit" + O + DOWN + b"\r" + S + Q)
        self.assertEqual(self.out.read_bytes(), b"editoriginal")

    def test_cancel_save_and_close(self):
        self.start()
        self.finish(b"keep" + Q + S + b"cancel" + C + b"!" + S + b"out\r" + Q)
        self.assertFalse((self.root / "cancel").exists())
        self.assertEqual(self.out.read_bytes(), b"keep!\n")

    def test_cut_one_line_to_empty_document(self):
        self.out.write_bytes(b"only\n")
        self.start("out")
        self.finish(MARK + X + S + Q)
        self.assertEqual(self.out.read_bytes(), b"")

    def test_save_undo_without_redo(self):
        self.out.write_bytes(b"before\n")
        self.start("out")
        self.finish(b"x" + S + Z + S + Q)
        self.assertEqual(self.out.read_bytes(), b"before\n")

    def test_empty_file_and_noop_edit(self):
        self.out.touch()
        self.start("out")
        self.finish(LEFT + UP + RIGHT + DOWN + b"\x7f" + DEL + Q)
        self.assertEqual(self.out.read_bytes(), b"")

    def test_tab_completion_on_scrolled_line(self):
        self.start()
        self.finish(b"example\r" + b"-" * 50 + b"exa\t" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"example\n" + b"-" * 50 + b"example\n")

    def test_f8_invalid_template_preserves_document(self):
        script = self.root / "example.lua"
        script.write_bytes(b"print(0)")
        self.start(script.name)
        self.send(b"--" + F8 + b"%\r")
        self.expect(b"Error")
        self.finish(b"\r" + S + Q)
        self.assertEqual(script.read_bytes(), b"--print(0)")

    def test_f5_never_runs_stale_file_after_save_failure(self):
        script = self.root / "sample.lua"
        script.write_text('print("must not run")\n')
        self.start(script.name, limited=True)
        self.send(b"--" + F5)
        self.expect(b"Save failed")
        self.assertNotIn(b"must not run\r\n", self.log)
        self.finish(b"\r" + Q + Q)
        self.assertEqual(script.read_bytes(), b'print("must not run")\n')

    def test_standalone_browser(self):
        name = "this-filename-is-longer-than-twenty.txt"
        (self.root / name).touch()
        self.start(ready=False, entry="modules/files.lua")
        self.expect(b"DirOffset")
        self.send(DOWN + b"\r")
        self.expect(name.encode())
        self.finish(C)

    def test_terminal_restored_after_lua_error(self):
        # Exercise the cleanup path in an isolated copy with a failing renderer.
        shutil.copytree(ROOT / "modules", self.root / "modules")
        shutil.copytree(ROOT / "libs", self.root / "libs")
        shutil.copyfile(ROOT / "morty.lua", self.root / "morty.lua")
        path = self.root / "modules/highlighter.lua"
        path.write_text(path.read_text().replace("return lang.highlight(str)",
                                                'error("render failed")'))
        self.start(ready=False, entry=self.root / "morty.lua")
        self.expect(b"render failed")
        self.finish(code=1)

    def test_join_and_backspace(self):
        self.out.write_bytes(b"ab\ncd\nef\n")
        self.start("out")
        self.finish(DOWN + b"\x7f!" + RIGHT * 2 + DEL + S + Q)
        self.assertEqual(self.out.read_bytes(), b"ab!cdef\n")

    def test_scroll_and_split(self):
        self.start()
        self.finish(b"a\r" * 20 + b"end" + HOME + b"\x1b[6~" + b"p" + END + b"!" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"a\n" * 13 + b"p" + b"a\n" * 7 + b"end!\n")

    def test_autocomplete_is_undoable(self):
        self.start()
        self.finish(b"example\rexa\t" + Z + Y + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"example\nexample\n")

    def test_language_and_tab(self):
        self.start()
        self.finish(F7 + DOWN * 4 + b"\r\tx" + Z + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"    \n")

    def test_no_loss_of_tabs_umlauts_and_line_endings(self):
        self.out.write_bytes("a\tÄöß\r\nHello\nlast".encode())
        self.start("out")
        self.finish(RIGHT * 4 + b"!" + END + b"?" + S + Q)
        self.assertEqual(self.out.read_bytes(), "a\tÄ!öß\r\nHello\nlast?".encode())

    def test_preserve_mode_and_file_symlink(self):
        self.out.write_bytes(b"a")
        self.out.chmod(0o751)
        link = self.root / "odd name's link"
        link.symlink_to(self.out)
        self.start(link.name)
        self.finish(b"x" + S + Q)
        self.assertTrue(link.is_symlink())
        self.assertEqual(self.out.read_bytes(), b"xa")
        self.assertEqual(self.out.stat().st_mode & 0o777, 0o751)

    def test_full_name_used_for_open_and_delete(self):
        # 40-column terminal, file list width is only 10 columns.
        prefix = self.root / "abcdefghij"
        prefix.write_bytes(b"keep")
        long = self.root / "abcdefghijk-long"
        long.write_bytes(b"delete")
        (self.root / "broken").symlink_to(self.root / "missing")
        self.start()
        self.finish(O + DOWN * 2 + b"\r!" + S + Q + O + DOWN * 2 + DEL + b"\r" + C + Q)
        self.assertFalse(long.exists())
        self.assertEqual(prefix.read_bytes(), b"keep")

    def test_do_not_follow_links_on_directory_delete(self):
        target = self.root / "target"
        target.mkdir()
        (target / "keep").write_bytes(b"ok")
        tree = self.root / "a"
        tree.mkdir()
        (tree / "shortcut").symlink_to(target)
        self.start()
        self.finish(O + DOWN + DEL + b"\r" + C + Q)
        self.assertFalse(tree.exists())
        self.assertEqual((target / "keep").read_bytes(), b"ok")

    def test_no_delete_with_unsaved_tab(self):
        self.out.write_bytes(b"abc")
        self.start("out")
        self.finish(b"x" + O + DOWN + DEL + b"\r\r" + C + S + Q)
        self.assertEqual(self.out.read_bytes(), b"xabc")

    def test_folder_name_is_literal(self):
        self.start()
        name = "Morten's $HOME folder"
        self.finish(O + N + b"/" + name.encode() + b"/nested\r" + C + Q)
        self.assertTrue((self.root / name / "nested").is_dir())

    def test_help_and_ss3(self):
        self.start()
        self.finish(b"ac\x08" + Q + b"\x1bODb" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"abc\n")

    # Morty 2.0 UTF-8 integration cases.
    def test_umlauts_keyboard_and_save(self):
        self.start()
        self.finish("Grüße aus Neustrelitz – schön!".encode() + Q + S + "Grüße.txt\r".encode())
        self.assertEqual((self.root / "Grüße.txt").read_text(), "Grüße aus Neustrelitz – schön!\n")

    def test_edit_wide_character(self):
        self.start()
        self.finish("A世界B".encode() + LEFT * 2 + b"\x7f" + "界".encode() + DEL + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "A界B\n")

    def test_combining_accent_backspace_is_one_character(self):
        self.start()
        self.finish("Ae\u0301B".encode() + LEFT + b"\x7f" + "ö".encode() + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "AöB\n")

    def test_combining_accent_typed_cursor_after_cluster(self):
        self.start()
        self.send("e\u0301".encode())
        self.expect(b"[1 / 2]")
        self.finish("!".encode() + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "e\u0301!\n")

    def test_flag_emoji_and_zwj_are_one_edit_unit(self):
        self.start()
        self.finish("a🇩🇪👩‍💻👍🏽b".encode() + LEFT + b"\x7f" + LEFT + DEL + LEFT + DEL + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "ab\n")

    def test_delete_emoji_variation_and_keycap(self):
        self.start()
        self.finish("☺️1️⃣Z".encode() + HOME + DEL * 2 + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "Z\n")

    def test_cursor_terminal_cells(self):
        self.start()
        self.log = b""
        self.send("A世é".encode())
        self.expect(b"[1 / 5]")
        self.expect(b"\x1b[2;5H")
        self.send(LEFT * 2)
        self.expect(b"[1 / 2]")
        self.expect(b"\x1b[2;2H")
        self.finish(b"!" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "A!世é\n")

    def test_vertical_movement_never_splits_wide_character(self):
        self.out.write_text("abc\n世界\n")
        self.start("out")
        self.finish(RIGHT + DOWN + b"!" + S + Q)
        self.assertEqual(self.out.read_text(), "abc\n!世界\n")

    def test_horizontal_scroll_wide_characters(self):
        self.start()
        value = "a" * 37 + "世界👩‍💻e\u0301" + "ö" * 50
        self.finish(value.encode() + LEFT * 50 + b"\x7f" + "Ä".encode() + END + b"!" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "a" * 37 + "世界👩‍💻Ä" + "ö" * 50 + "!\n")

    def test_no_utf8_split_at_right_edge_during_rendering(self):
        self.out.write_text("a" * 37 + "界👩‍💻á\n")
        self.start("out", ready=False)
        self.expect(b"[1 / 1]")
        first_frame = self.log
        self.send(END)
        self.expect(b"[1 / 43]")
        self.expect("界👩‍💻á".encode())
        self.log.decode("utf-8")
        first_frame.decode("utf-8")
        self.finish(Q)

    def test_unicode_save_dialog_backspace(self):
        self.start()
        self.finish("Text".encode() + S + "Platte👩‍💻".encode() + b"\x7f" + "Ä.txt\r".encode() + Q)
        self.assertEqual((self.root / "PlatteÄ.txt").read_text(), "Text\n")

    def test_unicode_browser_directory_and_file(self):
        folder = self.root / "Schöne Musik 世界"
        folder.mkdir()
        target = folder / "Ä – Ein sehr langer Name.txt"
        target.write_text("Grüße")
        self.start()
        self.finish(O + DOWN + b"\r" + DOWN + b"\r" + END + "!".encode() + S + Q + Q)
        self.assertEqual(target.read_text(), "Grüße!")

    def test_unicode_copy_cut_paste_across_tabs(self):
        self.start()
        self.finish("Mörtÿ 👋".encode() + MARK + X + N + V + S + b"out\r" + Q + Q + Q)
        self.assertEqual(self.out.read_text(), "Mörtÿ 👋\n")

    def test_unicode_undo_and_redo_across_resize(self):
        self.start()
        self.send("Mörtÿ👩‍💻".encode())
        self.expect(b"[1 / 8]")
        self.log = b""
        termios.tcsetwinsize(self.slave, (10, 28))
        self.proc.send_signal(signal.SIGWINCH)
        self.expect(b"\x1b[2J")
        self.finish(b"\x7f" + Z + Y + Z + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "Mörtÿ👩‍💻\n")

    def test_unicode_autocomplete(self):
        self.start()
        self.finish("Grüße\rGrü".encode() + b"\t" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "Grüße\nGrüße\n")

    def test_bracketed_paste_is_single_undo_and_preserves_indentation(self):
        self.start()
        data = "  Grüße\n\t世界 👩‍💻\nß".encode()
        self.finish(b"prefix" + b"\x1b[200~" + data + b"\x1b[201~" + Z + Y + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"prefix" + data + b"\n")

    def test_bracketed_paste_control_bytes_never_trigger_commands(self):
        self.start()
        data = "Grüße".encode() + b"\x11\x13\x1b[31m"
        self.finish(b"\x1b[200~" + data + b"\x1b[201~" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), data + b"\n")

    def test_bracketed_paste_filename(self):
        self.start()
        self.finish(b"x" + S + b"\x1b[200~" + "Schöne Datei 🎶.txt".encode() + b"\x1b[201~\r" + Q)
        self.assertEqual((self.root / "Schöne Datei 🎶.txt").read_bytes(), b"x\n")

    def test_invalid_utf8_roundtrip(self):
        self.out.write_bytes(b"a\xff\xc3\xa4\x80z")
        self.start("out")
        self.finish(END + b"!" + S + Q)
        self.assertEqual(self.out.read_bytes(), b"a\xff\xc3\xa4\x80z!")

    def test_malformed_input_does_not_consume_following_key(self):
        self.start()
        self.finish(b"a\xe2b\xc3" + S + b"out\r" + Q)
        self.assertEqual(self.out.read_bytes(), b"ab\n")

    def test_unicode_syntax_does_not_split_clusters(self):
        import re
        code = 'local Grüße = "世界 👩‍💻" -- É'
        filename = self.root / "code.lua"
        filename.write_text(code + "\n")
        self.start(filename.name, ready=False)
        self.expect("世界 👩‍💻".encode())
        self.expect(b"[1 / 1]")
        self.log.decode("utf-8")
        self.assertIn(code.encode(), re.sub(rb"\x1b\[[0-9;?]*[A-Za-z]", b"", self.log))
        self.finish(Q)

    def test_paste_middle_of_document(self):
        self.out.write_bytes("Ä親\r\nEnde".encode())
        self.start("out")
        self.finish(RIGHT + b"\x1b[200~" + "ö\n世界".encode() + b"\x1b[201~" + S + Q)
        self.assertEqual(self.out.read_bytes(), "Äö\r\n世界親\r\nEnde".encode())

    def test_typing_flag_before_existing_flag_does_not_interleave(self):
        self.start()
        self.finish("🇩🇪".encode() + HOME + "🇮🇪".encode() + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "🇮🇪🇩🇪\n")

    def test_random_grapheme_edit_sequences(self):
        # Compare random terminal edits with a simple independent model of
        # visible characters. Every choice is one extended grapheme cluster.
        import random
        rng = random.Random(20261218)
        alphabet = ["a", "Ä", "ß", "世", "e\u0301", "👩‍💻", "🇩🇪", "👍🏽", "☺️"]
        self.start()
        model, x, keys = [], 0, []
        for _ in range(500):
            op = rng.randrange(7)
            if op < 3:
                character = rng.choice(alphabet)
                keys.append(character.encode())
                model.insert(x, character)
                x += 1
            elif op == 3:
                keys.append(LEFT)
                x = max(0, x - 1)
            elif op == 4:
                keys.append(RIGHT)
                x = min(len(model), x + 1)
            elif op == 5:
                keys.append(b"\x7f")
                if x:
                    x -= 1
                    model.pop(x)
            else:
                keys.append(DEL)
                if x < len(model):
                    model.pop(x)
        self.finish(b"".join(keys) + S + b"out\r" + Q)
        self.assertEqual(self.out.read_text(), "".join(model) + "\n")

    @unittest.skipUnless(shutil.which("lua"), "F5 needs the lua command")
    def test_f5_f8_quoted_script(self):
        script = self.root / "Lennart's Lua $file.lua"
        script.write_text('print("ran this script")\n')
        self.start(script.name)
        for key in [F5, F8 + b"\r"]:
            self.send(key)
            self.expect(b"Press [ENTER]")
            self.assertIn(b"ran this script", self.log)
            self.send(b"\r")
            self.expect(b"[1 / 1]")
        self.finish(Q)

    @unittest.skipUnless(shutil.which("gcc"), "C compiler unavailable")
    def test_compile_and_run(self):
        src = self.root / "hello world's.c"
        src.write_text('#include <stdio.h>\nint main(void) {puts("success!");}\n')
        self.start(src.name)
        self.send(F5)
        self.expect(b"Compiler success")
        self.send(b"\r")
        self.expect(b"Press [ENTER]")
        self.assertIn(b"success!", self.log)
        self.finish(b"\r" + Q)


if __name__ == "__main__":
    unittest.main(verbosity=2)
