#!/usr/bin/env python3
"""Test scripts/package-macos-games.py on small stand-ins for the games and their libraries.

Builds a program that loads a library by absolute path, which loads another the same way; packages
it; deletes the originals and moves the tree; then runs it. Also checks that --check's rules reject
a library left behind, a binary that needs a later macOS and a missing library.

    python3 scripts/package-macos-games-test.py
"""

import importlib.util
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent / "package-macos-games.py"
spec = importlib.util.spec_from_file_location("package_macos_games", SCRIPT)
packager = importlib.util.module_from_spec(spec)
spec.loader.exec_module(packager)


def compile_c(source, output, *arguments, target=packager.DEPLOYMENT_TARGET):
    subprocess.run(["clang", "-arch", "arm64", f"-mmacosx-version-min={target}", "-x", "c", "-",
                    "-x", "none", *map(str, arguments), "-o", str(output)],
                   input=source, text=True, check=True, capture_output=True)


class PackageTest(unittest.TestCase):
    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp(prefix="package-macos-games-"))
        self.addCleanup(shutil.rmtree, self.root)
        self.originals = self.root / "originals"
        self.originals.mkdir()
        inner = self.originals / "libinner.dylib"
        outer = self.originals / "libouter.dylib"
        self.loader = self.originals / "libloader.dylib"
        self.driver = self.originals / "libdriver.dylib"
        self.game = self.originals / "game"
        compile_c("int inner(void) { return 40; }", inner, "-dynamiclib", "-install_name", inner)
        compile_c("int inner(void); int outer(void) { return inner() + 1; }", outer, "-dynamiclib",
                  inner, "-install_name", outer)
        for library, value in ((self.loader, 100), (self.driver, 1)):
            compile_c(f"int draw(void) {{ return {value}; }}", library, "-dynamiclib",
                      "-install_name", library)
        compile_c("int outer(void); int draw(void); int main(void) { return outer() + draw(); }",
                  self.game, outer, self.loader)

    def package(self):
        packager.package({"game": self.game}, {"libloader.dylib": self.driver},
                         self.root / "tree")
        return self.root / "tree"

    def test_runs_after_the_originals_are_gone(self):
        tree = self.package()
        self.assertEqual(packager.problems(tree), [])
        shutil.rmtree(self.originals)
        moved = tree.rename(self.root / "moved")
        # 42 = the two chained libraries (41) plus the replacement (1) rather than the original.
        self.assertEqual(subprocess.run([moved / "Helpers/game"]).returncode, 42)
        self.assertEqual(sorted(path.name for path in (moved / "Frameworks").iterdir()),
                         ["libdriver.dylib", "libinner.dylib", "libouter.dylib"])

    def test_removes_the_builders_home_folder(self):
        path = pathlib.Path.home() / "code/game.c"
        compile_c(f'#include <stdio.h>\nint main(void) {{ puts("{path}"); return 0; }}', self.game,
                  "-g")
        self.assertIn(str(path).encode(), self.game.read_bytes())
        tree = self.package()
        self.assertEqual(packager.problems(tree), [])
        printed = subprocess.run([tree / "Helpers/game"], capture_output=True, text=True).stdout
        self.assertEqual(len(printed.strip()), len(str(path)))
        self.assertTrue(printed.strip().endswith("x/code/game.c"))
        shutil.copy2(self.game, tree / "Helpers/game")
        self.assertTrue(any("home folder" in p for p in packager.problems(tree)))

    def test_rejects_an_unpackaged_binary(self):
        tree = self.package()
        shutil.copy2(self.game, tree / "Helpers/game")
        self.assertEqual(sum("only exists on this machine" in p for p in packager.problems(tree)),
                         2)

    def test_rejects_a_missing_library(self):
        tree = self.package()
        (tree / "Frameworks/libinner.dylib").unlink()
        self.assertTrue(any("not in the tree" in p for p in packager.problems(tree)))

    def test_copies_the_shaders_the_builds_share(self):
        builds = [self.root / "one", self.root / "two"]
        for build in builds:
            (build / "generated/spike-shaders").mkdir(parents=True)
            (build / "generated/spike-shaders/a.spv").write_bytes(b"same")
        packager.copy_shaders(builds, self.root / "tree")
        self.assertEqual((self.root / "tree/Resources/Shaders/a.spv").read_bytes(), b"same")
        (builds[1] / "generated/spike-shaders/a.spv").write_bytes(b"different")
        with self.assertRaises(SystemExit):
            packager.copy_shaders(builds, self.root / "other")

    def test_rejects_a_later_macos(self):
        compile_c("int main(void) { return 0; }", self.game, target="15.0")
        self.assertTrue(any("needs macOS 15.0" in p for p in packager.problems(self.package())))

    def test_rejects_an_import_older_systems_lack(self):
        # What the linker leaves behind when one object was compiled for macOS 26.
        symbol = packager.SYMBOLS_NEWER_THAN_TARGET[0]
        compile_c(f"int {symbol}(void); int main(void) {{ return {symbol}(); }}", self.game,
                  "-Wl,-undefined,dynamic_lookup")
        self.assertTrue(any("does not have" in p for p in packager.problems(self.package())))

    def test_rejects_a_tree_without_games(self):
        tree = self.package()
        (tree / "Helpers/game").unlink()
        self.assertIn("there are no games in Helpers", packager.problems(tree))


if __name__ == "__main__":
    if sys.platform != "darwin":
        sys.exit("this test needs macOS's otool, install_name_tool and codesign")
    unittest.main()
