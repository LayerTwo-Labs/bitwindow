import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from nightly_release import CLIENT_PATHS, nightly_release  # noqa: E402


class NightlyReleaseTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        self.git("init", "-q", "-b", "master")
        for client in CLIENT_PATHS:
            self.write(f"{client}/pubspec.yaml", f"name: {client}\nversion: 1.0.10\n\ndependencies:\n")
        self.commit("clients: release new version")

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args):
        subprocess.run(
            ["git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", *args],
            cwd=self.root,
            check=True,
            capture_output=True,
        )

    def write(self, path, text):
        full = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)

    def version(self, client):
        with open(os.path.join(self.root, client, "pubspec.yaml"), encoding="utf-8") as f:
            return [line for line in f.read().splitlines() if line.startswith("version:")][0]

    def test_no_change_bumps_nothing(self):
        self.assertEqual(nightly_release(self.root), [])
        self.assertEqual(self.version("thunder"), "version: 1.0.10")

    def test_a_sidechain_change_bumps_it_and_bitwindow(self):
        self.write("thunder/lib/main.dart", "void main() {}\n")
        self.commit("thunder: change")

        self.assertEqual(nightly_release(self.root), ["thunder", "bitwindow"])
        self.assertEqual(self.version("thunder"), "version: 1.0.11")
        self.assertEqual(self.version("bitwindow"), "version: 1.0.11")
        self.assertEqual(self.version("bitnames"), "version: 1.0.10")

    def test_a_shared_change_bumps_every_client(self):
        self.write("sail_ui/lib/a.dart", "\n")
        self.commit("sail_ui: change")

        self.assertEqual(sorted(nightly_release(self.root)), sorted(CLIENT_PATHS))

    def test_a_bitwindow_change_bumps_only_bitwindow(self):
        self.write("coinnews/server/main.go", "package main\n")
        self.commit("coinnews: change")

        self.assertEqual(nightly_release(self.root), ["bitwindow"])

    def test_a_file_outside_the_clients_bumps_nothing(self):
        self.write("dc-hub/server/main.go", "package main\n")
        self.write(".github/workflows/go.yml", "name: Go\n")
        self.commit("dc-hub: change")

        self.assertEqual(nightly_release(self.root), [])

    def test_a_release_counts_from_the_last_version_change_of_each_client(self):
        self.write("bitnames/lib/a.dart", "\n")
        self.commit("bitnames: change")
        self.write("bitnames/pubspec.yaml", "name: bitnames\nversion: 1.0.11\n\ndependencies:\n")
        self.write("bitwindow/pubspec.yaml", "name: bitwindow\nversion: 1.0.11\n\ndependencies:\n")
        self.commit("clients: release new version")
        self.write("bitnames/pubspec.yaml", "name: bitnames\nversion: 1.0.11\n\ndependencies:\n  a: ^1.0.0\n")
        self.commit("bitnames: add a dependency")

        self.assertEqual(nightly_release(self.root), ["bitnames", "bitwindow"])
        self.assertEqual(self.version("bitnames"), "version: 1.0.12")

    def test_a_pubspec_without_a_plain_version_fails(self):
        self.write("thunder/pubspec.yaml", "name: thunder\nversion: 1.0.10+3\n")
        self.commit("thunder: build number")
        self.write("thunder/lib/a.dart", "\n")
        self.commit("thunder: change")

        with self.assertRaises(RuntimeError):
            nightly_release(self.root)


if __name__ == "__main__":
    unittest.main()
