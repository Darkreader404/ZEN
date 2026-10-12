"""Fake-runtime tests only: no Windows program or graphics backend is executed."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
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
            " f.write(json.dumps({'argv':sys.argv[1:], 'cwd':os.getcwd(), 'env': {k:v for k,v in os.environ.items() if k.startswith(('WINE','DXMT_')) or k in {'CX_BOTTLE','CX_BOTTLE_PATH','CX_MANAGED_BOTTLE_PATH','CX_INITIALIZED'}}})+'\\n')\n"
            "prefix=pathlib.Path(os.environ['WINEPREFIX'])\n"
            "if sys.argv[1:2] == ['--create']:\n"
            " requested=pathlib.Path(sys.argv[sys.argv.index('--bottle')+1])\n"
            " if requested != prefix or prefix.exists(): sys.exit(6)\n"
            " prefix.mkdir()\n"
            " (prefix/'drive_c').mkdir()\n"
            " (prefix/'cxbottle.conf').write_text('fake CrossOver config')\n"
            " (prefix/'system.reg').write_text('fake registry')\n"
            "if sys.argv[1:] == ['wineboot', '--init']:\n"
            " (prefix/'drive_c').mkdir(exist_ok=True)\n"
            "if sys.argv[1:] == ['-w'] and (prefix/'busy').exists():\n"
            " time.sleep(10)\n"
            "if sys.argv[1:] == ['-w']:\n"
            " while (prefix/'wait-held').exists(): time.sleep(0.01)\n"
            " code=os.environ.get('ZEN_FAKE_WAIT_EXIT', os.environ.get('ZEN_FAKE_EXIT', '0'))\n"
            "else: code=os.environ.get('ZEN_FAKE_EXIT', '0')\n"
            "sys.exit(int(code))\n"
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

    def configure_crossover(self):
        self.engine_data["provider"] = "crossover"
        self.engine_data["bottle_template"] = "win10_64"
        self.engine_data["executables"]["cxbottle"] = dict(self.engine_data["executables"]["wine"])
        self.manifest.write_text(json.dumps(self.engine_data))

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

    def test_prefix_wait_is_opt_in_and_runs_after_successful_launch(self):
        self.initialize()
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.records()), 2)
        self.assertFalse(any(record["argv"] == ["-w"] for record in self.records()))
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe),
                              "--wait-for-exit", "--", "game argument")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([record["argv"] for record in self.records()[-2:]],
                         [[str(self.exe), "game argument"], ["-w"]])
        self.assertEqual(self.records()[-1]["env"]["WINEPREFIX"], str(self.prefix))

    def test_msi_prefix_wait_runs_after_successful_installer(self):
        self.initialize()
        result = self.run_cli("install-msi", "--prefix", str(self.prefix), "--msi", str(self.msi),
                              "--wait-for-exit", "--", "/qn")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([record["argv"] for record in self.records()[-2:]],
                         [["msiexec", "/i", str(self.msi), "/qn"], ["-w"]])

    def test_failed_foreground_invocation_waits_and_preserves_loader_error(self):
        self.initialize()
        environment = self.environment.copy()
        environment["ZEN_FAKE_EXIT"] = "7"
        environment["ZEN_FAKE_WAIT_EXIT"] = "9"
        for operation, target_flag, target in (("launch", "--exe", self.exe),
                                               ("install-msi", "--msi", self.msi)):
            with self.subTest(operation=operation):
                result = self.run_cli(operation, "--prefix", str(self.prefix), target_flag,
                                      str(target), "--wait-for-exit", env=environment)
                self.assertEqual(result.returncode, 7)
        self.assertEqual(len(self.records()), 5)
        self.assertEqual(sum(record["argv"] == ["-w"] for record in self.records()), 2)

    def test_wait_dry_run_reports_plan_without_starting_either_command(self):
        self.initialize()
        for operation, target_flag, target in (("launch", "--exe", self.exe),
                                               ("install-msi", "--msi", self.msi)):
            with self.subTest(operation=operation):
                result = self.run_cli(operation, "--prefix", str(self.prefix), target_flag,
                                      str(target), "--wait-for-exit", "--dry-run")
                self.assertEqual(result.returncode, 0, result.stderr)
                plan = json.loads(result.stdout)
                self.assertTrue(plan["wait_for_exit"])
                self.assertEqual(plan["wait_scope"], "prefix")
                self.assertEqual(plan["wait_argv"], [str(self.fake), "-w"])
        self.assertEqual(len(self.records()), 1)

    def test_wait_failure_exit_code_is_preserved(self):
        self.initialize()
        environment = self.environment.copy()
        environment["ZEN_FAKE_WAIT_EXIT"] = "9"
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe),
                              "--wait-for-exit", env=environment)
        self.assertEqual(result.returncode, 9)
        self.assertEqual(self.records()[-1]["argv"], ["-w"])

    def test_prefix_lifecycle_lock_remains_held_during_wait(self):
        self.initialize()
        gate = self.prefix / "wait-held"
        gate.write_text("fake prefix activity still alive")
        process = subprocess.Popen([sys.executable, str(ROOT / "zen_runtime.py"),
                                    "--engine", str(self.manifest), "launch", "--prefix", str(self.prefix),
                                    "--exe", str(self.exe), "--wait-for-exit"],
                                   env=self.environment, stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE, text=True)
        try:
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline:
                if self.records()[-1]["argv"] == ["-w"]:
                    break
                time.sleep(0.01)
            else:
                self.fail("Fake prefix waiter did not start")
            self.assertIsNone(process.poll())
            result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe))
            self.assertEqual(result.returncode, 2)
            self.assertIn("busy", result.stderr)
            self.assertEqual(len(self.records()), 3)
        finally:
            gate.unlink(missing_ok=True)
            _, stderr = process.communicate(timeout=5)
        self.assertEqual(process.returncode, 0, stderr)
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe))
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_failed_launcher_retains_lock_until_prefix_helpers_exit(self):
        self.initialize()
        gate = self.prefix / "wait-held"
        gate.write_text("fake helper outlived its failed launcher")
        environment = self.environment.copy()
        environment.update({"ZEN_FAKE_EXIT": "7", "ZEN_FAKE_WAIT_EXIT": "0"})
        process = subprocess.Popen([sys.executable, str(ROOT / "zen_runtime.py"),
                                    "--engine", str(self.manifest), "launch", "--prefix", str(self.prefix),
                                    "--exe", str(self.exe), "--wait-for-exit"],
                                   env=environment, stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE, text=True)
        try:
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline:
                if self.records()[-1]["argv"] == ["-w"]:
                    break
                time.sleep(0.01)
            else:
                self.fail("Failed launcher did not wait for its fake prefix helper")
            self.assertIsNone(process.poll())
            result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe))
            self.assertEqual(result.returncode, 2)
            self.assertIn("busy", result.stderr)
            self.assertEqual(len(self.records()), 3)
        finally:
            gate.unlink(missing_ok=True)
            process.communicate(timeout=5)
        self.assertEqual(process.returncode, 7)
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe))
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_crossover_initializer_receives_absent_exact_private_prefix(self):
        self.configure_crossover()
        self.initialize()
        record = self.records()[0]
        self.assertEqual(record["argv"], ["--create", "--bottle", str(self.prefix),
                                          "--scope", "private", "--template", "win10_64"])
        self.assertEqual(record["env"]["CX_BOTTLE"], str(self.prefix))
        self.assertEqual(record["env"]["CX_BOTTLE_PATH"], str(self.prefix.parent))
        self.assertTrue((self.prefix / ".zen-prefix.json").is_file())
        self.assertTrue((self.prefix / "cxbottle.conf").is_file())
        # The fake creator refuses an already-existing prefix, so success verifies no precreation.

    def test_crossover_launch_binds_requested_bottle_and_server_wait(self):
        self.configure_crossover()
        self.initialize()
        result = self.run_cli("launch", "--prefix", str(self.prefix), "--exe", str(self.exe),
                              "--wait-for-exit", "--", "literal game argument")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.records()[-2]["argv"], ["--bottle", str(self.prefix), "--scope", "private",
                                                    "--no-gui", str(self.exe), "literal game argument"])
        waiter = self.records()[-1]
        self.assertEqual(waiter["argv"], ["-w"])
        self.assertEqual(waiter["env"]["WINEPREFIX"], str(self.prefix))
        self.assertEqual(waiter["env"]["CX_BOTTLE"], str(self.prefix))

    def test_crossover_existing_prefix_is_refused_without_provider_invocation(self):
        self.configure_crossover()
        self.prefix.mkdir()
        sentinel = self.prefix / "keep.txt"
        sentinel.write_text("existing data")
        result = self.run_cli("init", "--prefix", str(self.prefix))
        self.assertEqual(result.returncode, 2)
        self.assertFalse(self.log.exists())
        self.assertEqual(sentinel.read_text(), "existing data")

    def test_crossover_inherited_binding_cannot_redirect_prefix(self):
        self.configure_crossover()
        environment = self.environment.copy()
        environment.update({"CX_BOTTLE": "default", "CX_BOTTLE_PATH": "/existing/user/bottles",
                            "CX_MANAGED_BOTTLE_PATH": "/existing/managed/bottles", "CX_INITIALIZED": "unsafe"})
        result = self.run_cli("init", "--prefix", str(self.prefix), env=environment)
        self.assertEqual(result.returncode, 0, result.stderr)
        record = self.records()[0]
        self.assertEqual(record["env"]["CX_BOTTLE"], str(self.prefix))
        self.assertEqual(record["env"]["CX_BOTTLE_PATH"], str(self.prefix.parent))
        self.assertNotIn("CX_INITIALIZED", record["env"])
        self.assertNotEqual(record["env"]["CX_MANAGED_BOTTLE_PATH"], "/existing/managed/bottles")

    def test_crossover_dry_run_does_not_create_parent_or_prefix(self):
        self.configure_crossover()
        prefix = self.root / "absent parent" / "new bottle"
        result = self.run_cli("init", "--prefix", str(prefix), "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        plan = json.loads(result.stdout)
        self.assertEqual(plan["argv"][-7:], ["--create", "--bottle", str(prefix),
                                           "--scope", "private", "--template", "win10_64"])
        self.assertEqual(plan["runtime_environment"]["CX_BOTTLE"], str(prefix))
        self.assertFalse(prefix.parent.exists())
        self.assertFalse(self.log.exists())

    def test_crossover_fields_and_creator_checksum_are_validated(self):
        self.configure_crossover()
        valid = json.loads(self.manifest.read_text())
        mutations = [dict(valid, provider=[]), dict(valid, provider="unsupported"),
                     dict(valid, bottle_template="win32"), dict(valid, bottle_template=None),
                     dict(valid, environment={"CX_BOTTLE": "default"})]
        missing_creator = json.loads(json.dumps(valid))
        missing_creator["executables"].pop("cxbottle")
        mutations.append(missing_creator)
        bad_checksum = json.loads(json.dumps(valid))
        bad_checksum["executables"]["cxbottle"]["sha256"] = "0" * 64
        mutations.append(bad_checksum)
        for value in mutations:
            with self.subTest(manifest=value):
                self.manifest.write_text(json.dumps(value))
                result = self.run_cli("check")
                self.assertEqual(result.returncode, 2)
                self.assertNotIn("Traceback", result.stderr)
        self.assertFalse(self.log.exists())


if __name__ == "__main__":
    unittest.main()
