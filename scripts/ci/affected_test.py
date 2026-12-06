import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from affected import affected  # noqa: E402

FILES = {
    "sidechain_core/pubspec.yaml": "dependencies:\n  logger:\n    path: ../third_party/logger\n  path: ^1.9.1\n",
    "sail_ui/pubspec.yaml": "dependencies:\n  sidechain_core:\n    path: ../sidechain_core\n",
    "thunder/pubspec.yaml": "dependencies:\n  sail_ui:\n    path: ../sail_ui\n",
    "thunder_bridge/pubspec.yaml": "name: thunder_bridge\n",
    "bitwindow/pubspec.yaml": (
        "dependencies:\n"
        "  thunder:\n    path: ../thunder\n"
        "  qr_flutter:\n    path: '../third_party/qr_flutter'\n"
        "  desktop_multi_window:\n    git:\n      path: packages/desktop_multi_window\n"
    ),
    "third_party/logger/pubspec.yaml": "name: logger\n",
    "third_party/qr_flutter/pubspec.yaml": "name: qr_flutter\n",
    "sqlitemigrate/go.mod": "module sqlitemigrate\n",
    "sidechain-orchestrator/go.mod": "module o\nreplace x/sqlitemigrate => ../sqlitemigrate\n",
    "bitwindow/server/go.mod": "module s\nreplace x/o => ../../sidechain-orchestrator\n",
    "difficulty/go.mod": "module difficulty\n",
}


class AffectedTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        for path, text in FILES.items():
            full = os.path.join(self.tmp.name, path)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, "w", encoding="utf-8") as f:
                f.write(text)

    def tearDown(self):
        self.tmp.cleanup()

    def run_affected(self, kind, *changed):
        return affected(kind, list(changed), self.tmp.name)

    def test_leaf_package_affects_only_itself(self):
        self.assertEqual(self.run_affected("dart", "thunder_bridge/lib/a.dart"), ["thunder_bridge"])

    def test_change_affects_packages_that_depend_on_it(self):
        self.assertEqual(self.run_affected("dart", "thunder/lib/a.dart"), ["thunder", "bitwindow"])

    def test_transitive_third_party_change(self):
        self.assertEqual(
            self.run_affected("dart", "third_party/logger/lib/a.dart"),
            ["sidechain_core", "sail_ui", "thunder", "bitwindow"],
        )

    def test_quoted_path_dependency(self):
        self.assertEqual(self.run_affected("dart", "third_party/qr_flutter/lib/a.dart"), ["bitwindow"])

    def test_nested_go_module_does_not_affect_dart_package(self):
        self.assertEqual(self.run_affected("dart", "bitwindow/server/main.go"), [])
        self.assertEqual(self.run_affected("go", "bitwindow/server/main.go"), ["bitwindow/server"])

    def test_go_replace_dependencies(self):
        self.assertEqual(
            self.run_affected("go", "sqlitemigrate/m.go"),
            ["bitwindow/server", "sidechain-orchestrator", "sqlitemigrate"],
        )

    def test_dart_change_affects_no_go_module(self):
        self.assertEqual(self.run_affected("go", "bitwindow/lib/main.dart"), [])

    def test_unrelated_file_affects_nothing(self):
        self.assertEqual(self.run_affected("dart", "README.md"), [])
        self.assertEqual(self.run_affected("go", "README.md"), [])

    def test_global_file_affects_every_package(self):
        self.assertEqual(len(self.run_affected("dart", ".github/workflows/dart.yml")), 11)
        self.assertEqual(len(self.run_affected("go", ".github/workflows/go.yml")), 9)


if __name__ == "__main__":
    unittest.main()
