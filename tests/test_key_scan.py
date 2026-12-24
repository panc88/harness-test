"""The private-key scan catches a key in the files and in every commit of a change.

These are the scan's tests from panc88/watcher, unchanged (dev-blueprint #60). Everything here is
invented. The private key header is put together while the test runs, so that this file does not
hold it and the scan does not stop at it.
"""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
KEY_SCAN = ROOT / ".github" / "scripts" / "check-private-keys.py"

KEY_HEADER = "-----BEGIN RSA PRIVATE" + " KEY-----"


class Repo:
    """A throwaway git repository that reads no settings of the machine it runs on."""

    def __init__(self, folder):
        self.folder = folder
        self.env = {
            "PATH": os.environ["PATH"],
            "HOME": folder,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_AUTHOR_NAME": "Test",
            "GIT_AUTHOR_EMAIL": "test@example.invalid",
            "GIT_COMMITTER_NAME": "Test",
            "GIT_COMMITTER_EMAIL": "test@example.invalid",
        }
        self.git("init", "-q", "-b", "main")

    def git(self, *args):
        done = subprocess.run(
            ["git", *args], cwd=self.folder, env=self.env, capture_output=True, text=True, check=True
        )
        return done.stdout.strip()

    def commit(self, name, text):
        Path(self.folder, name).write_text(text, encoding="utf-8")
        self.git("add", name)
        self.git("commit", "-q", "-m", "change " + name)
        return self.git("rev-parse", "HEAD")

    def run(self, *command):
        return subprocess.run(command, cwd=self.folder, env=self.env, capture_output=True, text=True)


class KeyScan(unittest.TestCase):
    def scan(self, repo, *commits):
        return repo.run(sys.executable, str(KEY_SCAN), *commits)

    def test_a_clean_repository_passes(self):
        with tempfile.TemporaryDirectory() as folder:
            repo = Repo(folder)
            base = repo.commit("notes.txt", "nothing to see\n")
            head = repo.commit("more.txt", "still nothing\n")
            for done in (self.scan(repo), self.scan(repo, base, head)):
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)

    def test_a_private_key_is_found(self):
        with tempfile.TemporaryDirectory() as folder:
            repo = Repo(folder)
            base = repo.commit("notes.txt", "nothing to see\n")
            head = repo.commit("id_invented", KEY_HEADER + "\ninvented\n")
            for done in (self.scan(repo), self.scan(repo, base, head)):
                self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
                self.assertIn("id_invented", done.stdout)
                self.assertNotIn(KEY_HEADER, done.stdout + done.stderr)

    def test_a_key_added_and_taken_out_again_is_found(self):
        with tempfile.TemporaryDirectory() as folder:
            repo = Repo(folder)
            base = repo.commit("notes.txt", "nothing to see\n")
            repo.commit("id_invented", KEY_HEADER + "\ninvented\n")
            repo.git("rm", "-q", "id_invented")
            repo.git("commit", "-q", "-m", "take it out again")
            head = repo.git("rev-parse", "HEAD")
            self.assertEqual(self.scan(repo).returncode, 0, "the files as they are now hold no key")
            done = self.scan(repo, base, head)
            self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
            self.assertIn("id_invented", done.stdout)

    def test_a_key_changed_away_inside_a_file_is_found(self):
        with tempfile.TemporaryDirectory() as folder:
            repo = Repo(folder)
            base = repo.commit("notes.txt", "nothing to see\n")
            repo.commit("notes.txt", KEY_HEADER + "\ninvented\n")
            head = repo.commit("notes.txt", "nothing to see, again\n")
            done = self.scan(repo, base, head)
            self.assertEqual(done.returncode, 1, done.stdout + done.stderr)

    def test_a_key_in_a_commit_message_is_found(self):
        with tempfile.TemporaryDirectory() as folder:
            repo = Repo(folder)
            base = repo.commit("notes.txt", "nothing to see\n")
            Path(folder, "more.txt").write_text("still nothing\n", encoding="utf-8")
            repo.git("add", "more.txt")
            repo.git("commit", "-q", "-m", "see " + KEY_HEADER)
            done = self.scan(repo, base, repo.git("rev-parse", "HEAD"))
            self.assertEqual(done.returncode, 1, done.stdout + done.stderr)

    def test_a_key_stored_as_utf_16_is_found(self):
        with tempfile.TemporaryDirectory() as folder:
            repo = Repo(folder)
            base = repo.commit("notes.txt", "nothing to see\n")
            Path(folder, "id_invented").write_bytes((KEY_HEADER + "\n").encode("utf-16"))
            repo.git("add", "id_invented")
            repo.git("commit", "-q", "-m", "another form")
            done = self.scan(repo, base, repo.git("rev-parse", "HEAD"))
            self.assertEqual(done.returncode, 1, done.stdout + done.stderr)

    def test_what_cannot_be_checked_is_not_a_pass(self):
        with tempfile.TemporaryDirectory() as folder:
            repo = Repo(folder)
            base = repo.commit("notes.txt", "nothing to see\n")
            head = repo.commit("id_invented", KEY_HEADER + "\ninvented\n")
            repo.git("rm", "-q", "id_invented")
            repo.git("commit", "-q", "-m", "take it out again")
            last = repo.git("rev-parse", "HEAD")
            for commits in ((last, base), (base, "no-such-commit"), (base,), (base, head, last)):
                done = self.scan(repo, *commits)
                with self.subTest(commits=len(commits)):
                    self.assertEqual(done.returncode, 2, done.stdout + done.stderr)
