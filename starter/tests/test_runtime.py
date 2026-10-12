"""Fake-runtime tests only: no Windows program or graphics backend is executed."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
from argparse import Namespace
import importlib.util


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("zen_runtime", ROOT / "zen_runtime.py")
RUNTIME = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RUNTIME)


class RuntimeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="zen test ")
        self.root = Path(self.temp.name).resolve()
        self.log = self.root / "runtime log.jsonl"
        self.prefix = self.root / "prefix with spaces"
        self.fake = self.root / "fake runtime"
        self.fake.write_text(
            "#!" + sys.executable + "\n"
            "import json, os, pathlib, sys, time\n"
            "with open(os.environ['ZEN_FAKE_LOG'], 'a') as f:\n"
            " f.write(json.dumps({'argv':sys.argv[1:], 'cwd':os.getcwd(), 'env': {k:v for k,v in os.environ.items() if k.startswith(('WINE','DXMT_'))}})+'\\n')\n"
            "prefix=pathlib.Path(os.environ['WINEPREFIX'])\n"
            "if sys.argv[1:] == ['wineboot', '--init']:\n"
            " (prefix/'drive_c').mkdir(exist_ok=True)\n"
            "if sys.argv[1:] == ['-w'] and (prefix/'busy').exists():\n"
            " time.sleep(10)\n"
            "sys.exit(int(os.environ.get('ZEN_FAKE_EXIT', '0')))\n"
        )
        self.fake.chmod(0o755)
        sha = hashlib.sha256(self.fake.read_bytes()).hexdigest()
        self.manifest = self.root / "engine.json"
        self.engine_data = {
            "schema_version": 1, "engine_id": "test-pinned-runtime",
            "version": "fake-1", "graphics_backend": "builtin",
            "host_argv_prefix": [], "environment": {"WINEDEBUG": "-all"},
            "executables": {key: {"path": str(self.fake), "sha256": sha}
                            for key in ("wine", "wineserver")},
        }
        self.manifest.write_text(json.dumps(self.engine_data))
        self.environment = os.environ.copy()
        self.environment["ZEN_FAKE_LOG"] = str(self.log)
        self.exe = self.root / "game with spaces.exe"
        self.exe.write_bytes(b"fake PE fixture")
        self.msi = self.root / "installer with spaces.msi"
        self.msi.write_bytes(b"fake MSI fixture")

    def tearDown(self):
        self.temp.cleanup()

    def run_cli(self, *arguments, env=None):
        return subprocess.run([sys.executable, str(ROOT / "zen_runtime.py"),
                               "--engine", str(self.manifest), *arguments],
                              env=env or self.environment, capture_output=True, text=True)

    def initialize(self):
        result = self.run_cli("init", "--prefix", str(self.prefix))
        self.assertEqual(result.returncode, 0, result.stderr)

    def records(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_initialize_64_bit_prefix_and_reject_reinitialization(self):
        self.initialize()
        record = self.records()[0]
        self.assertEqual(record["argv"], ["wineboot", "--init"])
        self.assertEqual(record["env"]["WINEARCH"], "win64")
        self.assertEqual(record["env"]["WINEPREFIX"], str(self.prefix))
        result = self.run_cli("init", "--prefix", str(self.prefix))
        self.assertEqual(result.returncode, 2)

    def test_launch_preserves_spaces_metacharacters_and_argv(self):
        self.initialize()
        sentinel = self.root / "must not appear"
        token = "literal; $(touch '" + str(sentinel) + "') `echo nope`"
        result = self.run_cli("launch", "--prefix", str(self.prefix),
                              "--exe", str(self.exe), "--", "--flag", "a b", token)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.records()[-1]["argv"], [str(self.exe), "--flag", "a b", token])
        self.assertFalse(sentinel.exists())

    def test_msi_arguments_remain_distinct(self):
        self.initialize()
        result = self.run_cli("install-msi", "--prefix", str(self.prefix),
                              "--msi", str(self.msi), "--", "/qn", "PROPERTY=a b")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.records()[-1]["argv"],
                         ["msiexec", "/i", str(self.msi), "/qn", "PROPERTY=a b"])

    def test_unrelated_inherited_wine_and_graphics_settings_are_removed(self):
        self.initialize()
        environment = self.environment.copy()
        environment.update({"WINEDLLOVERRIDES": "dxgi=n,b", "WINEARCH": "win32",
                            "DXMT_CONFIG": "unknown=123", "WINEPREFIX": "/wrong"})
        result = self.run_cli("launch", "--prefix", str(self.prefix),
                              "--exe", str(self.exe), env=environment)
        self.assertEqual(result.returncode, 0, result.stderr)
        last = self.records()[-1]["env"]
        self.assertNotIn("WINEDLLOVERRIDES", last)
        self.assertNotIn("WINEARCH", last)
        self.assertNotIn("DXMT_CONFIG", last)
        self.assertEqual(last["WINEPREFIX"], str(self.prefix))

    def test_hash_mismatch_rejects_execution(self):
        self.fake.write_text(self.fake.read_text() + "# changed\n")
        result = self.run_cli("check")
        self.assertEqual(result.returncode, 2)
        self.assertIn("SHA-256 mismatch", result.stderr)
        self.assertFalse(self.log.exists())

    def test_relative_path_is_rejected(self):
        result = self.run_cli("init", "--prefix", "relative-prefix")
        self.assertEqual(result.returncode, 2)
        self.assertIn("absolute", result.stderr)

    def test_manifest_change_requires_separate_prefix(self):
        self.initialize()
        self.engine_data["engine_id"] = "different-engine"
        self.manifest.write_text(json.dumps(self.engine_data))
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe))
        self.assertEqual(result.returncode, 2)
        self.assertEqual(len(self.records()), 1)

    def test_profile_backend_mismatch_is_rejected(self):
        self.initialize()
        profile = self.root / "profile.json"
        profile.write_text(json.dumps({"schema_version": 1, "backend": "dxmt", "environment": {}}))
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe),
                              "--profile", str(profile))
        self.assertEqual(result.returncode, 2)
        self.assertEqual(len(self.records()), 1)

    def test_full_copy_requires_quiescence_and_preserves_data(self):
        self.initialize()
        (self.prefix / "drive_c" / "save.dat").write_text("save fixture")
        destination = self.root / "cloned prefix"
        result = self.run_cli("clone", "--source", str(self.prefix),
                              "--destination", str(destination), "--allow-full-copy")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((destination / "drive_c" / "save.dat").read_text(), "save fixture")
        self.assertEqual(self.records()[-1]["argv"], ["-w"])

    @unittest.skipUnless(sys.platform == "darwin", "APFS clone requires macOS")
    def test_real_clone_primitive_with_fake_runtime(self):
        self.initialize()
        (self.prefix / "drive_c" / "save.dat").write_text("original")
        destination = self.root / "APFS cloned prefix"
        result = self.run_cli("clone", "--source", str(self.prefix), "--destination", str(destination))
        self.assertEqual(result.returncode, 0, result.stderr)
        (destination / "drive_c" / "save.dat").write_text("independent")
        self.assertEqual((self.prefix / "drive_c" / "save.dat").read_text(), "original")

    def test_busy_prefix_is_not_cloned_or_killed(self):
        self.initialize()
        (self.prefix / "busy").write_text("still running")
        destination = self.root / "busy clone"
        result = self.run_cli("clone", "--source", str(self.prefix),
                              "--destination", str(destination), "--allow-full-copy",
                              "--wait-timeout", "0.1")
        self.assertEqual(result.returncode, 2)
        self.assertIn("close its applications", result.stderr)
        self.assertFalse(destination.exists())
        self.assertTrue((self.prefix / "busy").exists())
        self.assertEqual(self.records()[-1]["argv"], ["-w"])
        self.assertFalse(any("-k" in record["argv"] for record in self.records()))

    def test_managed_lock_prevents_concurrent_operation(self):
        self.initialize()
        with (self.prefix / ".zen-lifecycle.lock").open("r+") as lock:
            fcntl.flock(lock.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe))
        self.assertEqual(result.returncode, 2)
        self.assertIn("busy", result.stderr)
        self.assertEqual(len(self.records()), 1)

    def test_dry_run_does_not_create_prefix_or_start_engine(self):
        result = self.run_cli("init", "--prefix", str(self.prefix), "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.prefix.exists())
        self.assertFalse(self.log.exists())
        self.assertEqual(json.loads(result.stdout)["argv"][-2:], ["wineboot", "--init"])

    def test_target_exit_code_is_preserved(self):
        self.initialize()
        environment = self.environment.copy()
        environment["ZEN_FAKE_EXIT"] = "7"
        result = self.run_cli("launch", "--prefix", str(self.prefix),
                              "--exe", str(self.exe), env=environment)
        self.assertEqual(result.returncode, 7)

    def test_shell_wrapper_forwards_argv_without_interpolation(self):
        self.initialize()
        environment = self.environment.copy()
        environment["ZEN_PYTHON"] = sys.executable
        arguments = [str(ROOT / "bin" / "zen-run"), "--engine", str(self.manifest),
                     "launch", "--prefix", str(self.prefix), "--exe", str(self.exe),
                     "--", "literal `echo x`", "space value"]
        result = subprocess.run(arguments, env=environment, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.records()[-1]["argv"],
                         [str(self.exe), "literal `echo x`", "space value"])

    def test_gptk_adapter_dry_run_does_not_copy_payload(self):
        wine_root = self.root / "private matched Wine"
        (wine_root / "bin").mkdir(parents=True)
        (wine_root / "lib").mkdir()
        redist = self.root / "GPTK2 redist lib"
        redist.mkdir()
        (redist / "fake.framework").write_text("not an Apple payload")
        result = subprocess.run([str(ROOT / "adapters" / "gptk2-overlay-sample.sh"),
                                 str(wine_root), str(redist)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Preparation only:", result.stdout)
        self.assertFalse((wine_root / "lib" / "fake.framework").exists())
        result = subprocess.run([str(ROOT / "adapters" / "gptk2-overlay-sample.sh"),
                                 str(wine_root), str(redist), "--apply"],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertFalse((wine_root / "lib" / "fake.framework").exists())

    def test_dxmt_profile_for_matching_engine_preserves_documented_settings(self):
        self.engine_data["graphics_backend"] = "dxmt"
        self.manifest.write_text(json.dumps(self.engine_data))
        self.initialize()
        config = self.root / "dxmt 30 spatial.conf"
        config.write_text((ROOT / "profiles" / "dxmt-30-spatial.conf").read_text())
        profile = self.root / "dxmt profile.json"
        profile.write_text(json.dumps({
            "schema_version": 1, "backend": "dxmt",
            "environment": {"DXMT_METALFX_SPATIAL_SWAPCHAIN": "1",
                            "DXMT_CONFIG_FILE": str(config)},
        }))
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe),
                              "--profile", str(profile))
        self.assertEqual(result.returncode, 0, result.stderr)
        environment = self.records()[-1]["env"]
        self.assertEqual(environment["DXMT_METALFX_SPATIAL_SWAPCHAIN"], "1")
        self.assertEqual(environment["DXMT_CONFIG_FILE"], str(config))
        self.assertNotIn("WINEDLLOVERRIDES", environment)

    def test_launch_defaults_to_executable_parent_and_supports_absolute_cwd(self):
        self.initialize()
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.records()[-1]["cwd"], str(self.exe.parent))
        working = self.root / "explicit working directory"
        working.mkdir()
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe),
                              "--cwd", str(working), "--", "separate argument")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.records()[-1]["cwd"], str(working))
        self.assertEqual(self.records()[-1]["argv"], [str(self.exe), "separate argument"])

    def test_msi_defaults_to_installer_parent(self):
        self.initialize()
        result = self.run_cli("install-msi", "--prefix", str(self.prefix), "--msi", str(self.msi))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.records()[-1]["cwd"], str(self.msi.parent))

    def test_launch_dry_run_reports_cwd_and_does_not_start_engine(self):
        self.initialize()
        working = self.root / "dry run working directory"
        working.mkdir()
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe),
                              "--cwd", str(working), "--dry-run", "--", "a b")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["cwd"], str(working))
        self.assertEqual(json.loads(result.stdout)["argv"][-2:], [str(self.exe), "a b"])
        self.assertEqual(len(self.records()), 1)

    def test_invalid_working_directory_is_rejected(self):
        self.initialize()
        for value in ("relative", str(self.root / "absent directory"), str(self.exe)):
            with self.subTest(cwd=value):
                result = self.run_cli("launch", "--prefix", str(self.prefix),
                                      "--exe", str(self.exe), "--cwd", value)
                self.assertEqual(result.returncode, 2)
        self.assertEqual(len(self.records()), 1)

    def test_malformed_executable_specs_produce_actionable_error(self):
        for bad_specs in ([], None, {"wine": [], "wineserver": {}},
                          {"wine": None, "wineserver": {}},
                          {"wine": {"path": None}, "wineserver": {}}):
            with self.subTest(executables=bad_specs):
                malformed = dict(self.engine_data, executables=bad_specs)
                self.manifest.write_text(json.dumps(malformed))
                result = self.run_cli("check")
                self.assertEqual(result.returncode, 2)
                self.assertNotIn("Traceback", result.stderr)
                self.assertIn("zen-run:", result.stderr)
        self.assertFalse(self.log.exists())

    @unittest.skipUnless(sys.platform in {"darwin", "linux"}, "Requires supported exclusive rename")
    def test_competing_empty_destination_is_preserved_at_publication(self):
        self.initialize()
        destination = self.root / "racing destination"
        competing_inode = []
        original_publish = RUNTIME.publish_directory_no_replace
        def create_competing_destination_and_publish(source, target):
            destination.mkdir()
            competing_inode.append(destination.stat().st_ino)
            return original_publish(source, target)
        arguments = Namespace(source=str(self.prefix), destination=str(destination),
                              allow_full_copy=True, dry_run=False, wait_timeout=1)
        engine = RUNTIME.Engine(str(self.manifest))
        with mock.patch.dict(os.environ, self.environment), \
                mock.patch.object(RUNTIME, "publish_directory_no_replace",
                                  side_effect=create_competing_destination_and_publish):
            with self.assertRaisesRegex(RUNTIME.RunnerError, "destination appeared"):
                RUNTIME.clone_prefix(arguments, engine)
        self.assertTrue(destination.is_dir())
        self.assertEqual(destination.stat().st_ino, competing_inode[0])
        self.assertEqual(list(destination.iterdir()), [])
        self.assertEqual(list(self.root.glob(".zen-clone-*")), [])
        self.assertTrue((self.prefix / ".zen-prefix.json").is_file())

    def test_unsupported_publication_platform_fails_without_mutation(self):
        source = self.root / "staged directory"
        source.mkdir()
        destination = self.root / "new destination"
        with mock.patch.object(RUNTIME.platform, "system", return_value="Unsupported"):
            with self.assertRaisesRegex(RUNTIME.RunnerError, "No atomic exclusive rename"):
                RUNTIME.publish_directory_no_replace(source, destination)
        self.assertTrue(source.is_dir())
        self.assertFalse(destination.exists())


if __name__ == "__main__":
    unittest.main()
