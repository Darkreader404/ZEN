#!/usr/bin/env python3
"""Reference Wine prefix manager. No downloads, shell evaluation, or process killing."""
import argparse
import contextlib
import ctypes
import errno
import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import uuid


class RunnerError(Exception):
    pass


def absolute(value):
    if not isinstance(value, (str, os.PathLike)):
        raise RunnerError("Path must be a string or filesystem path")
    path = Path(value)
    if not path.is_absolute():
        raise RunnerError("Use an absolute path: " + str(value))
    return path.resolve()


def read_json(path):
    try:
        value = json.loads(path.read_text())
    except (OSError, ValueError) as error:
        raise RunnerError("Cannot read JSON " + str(path) + ": " + str(error)) from error
    if not isinstance(value, dict):
        raise RunnerError("JSON root must be an object: " + str(path))
    return value


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def require_argv(value, name):
    if not isinstance(value, list) or any(not isinstance(v, str) or "\0" in v for v in value):
        raise RunnerError(name + " must be a list of strings without NUL bytes")
    return value


def require_env(value):
    if not isinstance(value, dict):
        raise RunnerError("environment must be an object")
    for key, item in value.items():
        if (not isinstance(key, str) or not key or "=" in key or "\0" in key
                or not isinstance(item, str) or "\0" in item):
            raise RunnerError("Environment names and values must be valid strings")
        if key in {"WINEPREFIX", "WINEARCH"}:
            raise RunnerError(key + " is controlled by the manager")
    return value


class Engine:
    def __init__(self, manifest):
        self.path = absolute(manifest)
        self.data = read_json(self.path)
        if self.data.get("schema_version") != 1:
            raise RunnerError("Unsupported manifest schema")
        if not isinstance(self.data.get("engine_id"), str) or not self.data["engine_id"]:
            raise RunnerError("Manifest requires an engine_id")
        if not isinstance(self.data.get("version"), str) or not self.data["version"]:
            raise RunnerError("Manifest requires a pinned version")
        self.identity = self.data["engine_id"]
        self.provider = self.data.get("provider", "wine")
        if not isinstance(self.provider, str) or self.provider not in {"wine", "crossover"}:
            raise RunnerError("Unsupported engine provider")
        self.bottle_template = None
        if self.provider == "crossover":
            self.bottle_template = self.data.get("bottle_template")
            if self.bottle_template != "win10_64":
                raise RunnerError("CrossOver provider requires the supported win10_64 bottle_template")
        self.fingerprint = hashlib.sha256(self.path.read_bytes()).hexdigest()
        self.environment = require_env(self.data.get("environment", {}))
        self.binding_variables = {"CX_BOTTLE", "CX_BOTTLE_PATH", "CX_MANAGED_BOTTLE_PATH",
                                  "CX_INITIALIZED", "CX_BOTTLE_LOCKED"}
        if self.provider == "crossover" and self.binding_variables.intersection(self.environment):
            raise RunnerError("CrossOver bottle binding variables are controlled by the manager")
        self.prefix_argv = require_argv(self.data.get("host_argv_prefix", []), "host_argv_prefix")
        if self.prefix_argv:
            host = absolute(self.prefix_argv[0])
            if not host.is_file() or not os.access(host, os.X_OK):
                raise RunnerError("Host command is not executable: " + str(host))
        self.executables = {}
        executable_specs = self.data.get("executables")
        if not isinstance(executable_specs, dict):
            raise RunnerError("Manifest executables must be an object")
        names = ("wine", "wineserver", "cxbottle") if self.provider == "crossover" else ("wine", "wineserver")
        for name in names:
            spec = executable_specs.get(name)
            if not isinstance(spec, dict):
                raise RunnerError("Manifest executable specification for " + name + " must be an object")
            executable = absolute(spec.get("path", ""))
            if not executable.is_file() or not os.access(executable, os.X_OK):
                raise RunnerError("Missing executable for " + name + ": " + str(executable))
            expected = spec.get("sha256", "")
            if (not isinstance(expected, str) or len(expected) != 64
                    or any(c not in "0123456789abcdef" for c in expected)):
                raise RunnerError("Provide an actual lowercase SHA-256 for " + name)
            if digest(executable) != expected:
                raise RunnerError("SHA-256 mismatch for " + name)
            self.executables[name] = executable

    def argv(self, name, arguments, prefix=None):
        argv = self.prefix_argv + [str(self.executables[name])]
        if self.provider == "crossover" and name == "wine":
            if prefix is None:
                raise RunnerError("CrossOver Wine invocation requires an explicit prefix")
            argv += ["--bottle", str(prefix), "--scope", "private", "--no-gui"]
        return argv + list(arguments)

    def env(self, prefix, profile=None, initializing=False):
        env = os.environ.copy()
        # Avoid inheriting a different compatibility stack's graphics/architecture settings.
        for key in list(env):
            if (key.startswith(("WINE", "DXVK_", "DXMT_"))
                    or key in {"MTL_HUD_ENABLED", "D3DMETAL_FRAMEWORK_PATH"}
                    or (self.provider == "crossover" and key.startswith("CX_"))):
                env.pop(key)
        env.update(self.environment)
        if profile is not None:
            profile_path = absolute(profile)
            data = read_json(profile_path)
            if data.get("schema_version") != 1:
                raise RunnerError("Unsupported profile schema")
            backend = data.get("backend", "engine-default")
            if backend not in {"engine-default", self.data.get("graphics_backend")}:
                raise RunnerError("Profile backend does not match this engine variant")
            additions = require_env(data.get("environment", {}))
            if self.provider == "crossover" and self.binding_variables.intersection(additions):
                raise RunnerError("CrossOver bottle binding variables are controlled by the manager")
            if "DXMT_CONFIG_FILE" in additions:
                config = absolute(additions["DXMT_CONFIG_FILE"])
                if not config.is_file():
                    raise RunnerError("DXMT configuration file does not exist")
            env.update(additions)
        env["WINEPREFIX"] = str(prefix)
        if self.provider == "crossover":
            env["CX_BOTTLE"] = str(prefix)
            env["CX_BOTTLE_PATH"] = str(prefix.parent)
            env["CX_MANAGED_BOTTLE_PATH"] = str(prefix.parent / ".zen-unused-managed-bottles")
        if initializing:
            # New WoW64 engines use a 64-bit prefix; never create a win32 prefix here.
            env["WINEARCH"] = "win64"
        return env


def marker_path(prefix):
    return prefix / ".zen-prefix.json"


def metadata(engine, state="ready"):
    return {"schema_version": 1, "engine_id": engine.identity,
            "manifest_sha256": engine.fingerprint, "state": state}


def write_marker(prefix, value):
    temporary = prefix / (".zen-marker-" + uuid.uuid4().hex)
    temporary.write_text(json.dumps(value, indent=2) + "\n")
    os.replace(temporary, marker_path(prefix))


def verify_prefix(engine, prefix):
    if not prefix.is_dir():
        raise RunnerError("Prefix does not exist: " + str(prefix))
    data = read_json(marker_path(prefix))
    if data != metadata(engine):
        raise RunnerError("Prefix is unfinished or belongs to a different engine manifest")


@contextlib.contextmanager
def locked_path(lock):
    # Do not follow an untrusted lock-file symlink.
    descriptor = os.open(lock, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RunnerError("Prefix is busy in another managed operation") from error
        yield
    finally:
        os.close(descriptor)


@contextlib.contextmanager
def locked(prefix):
    with locked_path(prefix / ".zen-lifecycle.lock"):
        yield


def quiescent(engine, prefix, seconds):
    # -w waits for this prefix's server; it does not kill or change existing Wine processes.
    try:
        result = subprocess.run(engine.argv("wineserver", ["-w"]),
                                env=engine.env(prefix), timeout=seconds, check=False)
    except subprocess.TimeoutExpired as error:
        # Python stops only its local waiting probe, never the Wine server or application.
        raise RunnerError("Prefix still has Wine activity; close its applications before cloning") from error
    if result.returncode:
        raise RunnerError("Wineserver quiescence probe failed")


def execution_plan(argv, env, cwd=None, wait_argv=None):
    keys = {key: value for key, value in env.items()
            if key.startswith(("WINE", "DXMT_", "DXVK_"))
            or key in {"MTL_HUD_ENABLED", "CX_BOTTLE", "CX_BOTTLE_PATH", "CX_MANAGED_BOTTLE_PATH"}}
    print(json.dumps({"argv": argv, "runtime_environment": keys,
                      "cwd": str(cwd) if cwd is not None else os.getcwd(),
                      "wait_for_exit": wait_argv is not None,
                      "wait_scope": "prefix" if wait_argv is not None else None,
                      "wait_argv": wait_argv}, indent=2))


def run_checked(argv, env, dry_run=False, cwd=None):
    if dry_run:
        execution_plan(argv, env, cwd)
        return 0
    return subprocess.run(argv, env=env, cwd=cwd, check=False).returncode


def init_prefix(args, engine):
    prefix = absolute(args.prefix)
    if prefix.exists():
        raise RunnerError("Initialization requires a new, absent prefix directory")
    if engine.provider == "crossover":
        argv = engine.argv("cxbottle", ["--create", "--bottle", str(prefix), "--scope", "private",
                                       "--template", engine.bottle_template])
    else:
        argv = engine.argv("wine", ["wineboot", "--init"])
    env = engine.env(prefix, initializing=True)
    if args.dry_run:
        return run_checked(argv, env, True)
    if engine.provider == "crossover":
        # cxbottle's supported creator requires an absent prefix. Lock its private parent instead.
        prefix.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        key = hashlib.sha256(os.fsencode(prefix)).hexdigest()
        with locked_path(prefix.parent / (".zen-initialize-" + key + ".lock")):
            if prefix.exists():
                raise RunnerError("Initialization requires a new, absent prefix directory")
            result = run_checked(argv, env)
            if result:
                raise RunnerError("CrossOver bottle creation failed; any partial bottle was retained for inspection")
            if not prefix.is_dir() or not (prefix / "cxbottle.conf").is_file() or not (prefix / "system.reg").is_file():
                raise RunnerError("CrossOver creator did not produce a valid bottle at the requested prefix")
            write_marker(prefix, metadata(engine))
        return 0
    prefix.mkdir(parents=True, mode=0o700)
    write_marker(prefix, metadata(engine, "initializing"))
    with locked(prefix):
        result = run_checked(argv, env)
        if result:
            raise RunnerError("wineboot failed; unfinished prefix retained for inspection")
        write_marker(prefix, metadata(engine))
    return 0


def launch(args, engine, msi=False):
    prefix = absolute(args.prefix)
    verify_prefix(engine, prefix)
    program = absolute(args.msi if msi else args.exe)
    extension = ".msi" if msi else ".exe"
    if not program.is_file() or program.suffix.lower() != extension:
        raise RunnerError("Choose an existing absolute " + extension + " path")
    working_directory = absolute(args.cwd) if args.cwd is not None else program.parent
    if not working_directory.is_dir():
        raise RunnerError("Working directory must be an existing absolute directory")
    trailing = args.arguments
    if trailing[:1] == ["--"]:
        trailing = trailing[1:]
    # Every argument is passed separately; no shell interpolates any of these values.
    command = ["msiexec", "/i", str(program)] if msi else [str(program)]
    env = engine.env(prefix, args.profile)
    launch_argv = engine.argv("wine", command + trailing, prefix=prefix)
    wait_argv = engine.argv("wineserver", ["-w"]) if args.wait_for_exit else None
    with locked(prefix):
        if args.dry_run:
            execution_plan(launch_argv, env, working_directory, wait_argv)
            return 0
        result = run_checked(launch_argv, env, cwd=working_directory)
        # Keep the managed lifecycle lock until this prefix's Wine activity has exited.
        # This tracks the prefix, including other launchers/services, not an exact game PID.
        # A failing loader can still leave helper processes alive in the prefix.
        if wait_argv is not None:
            wait_result = run_checked(wait_argv, env, cwd=working_directory)
            return result if result != 0 else wait_result
        return result


def publish_directory_no_replace(source, destination):
    """Atomically publish a staged directory; never replace a competing destination."""
    system = platform.system()
    library = ctypes.CDLL(None, use_errno=True)
    if system == "Darwin":
        # macOS SDK sys/stdio.h: RENAME_EXCL=0x00000004, available since macOS 10.12.
        try:
            rename = library.renamex_np
        except AttributeError as error:
            raise RunnerError("Atomic exclusive rename is unavailable on this macOS") from error
        rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
        rename.restype = ctypes.c_int
        result = rename(os.fsencode(source), os.fsencode(destination), 0x00000004)
    elif system == "Linux":
        # Linux renameat2(2): AT_FDCWD=-100 and RENAME_NOREPLACE=1.
        try:
            rename = library.renameat2
        except AttributeError as error:
            raise RunnerError("Atomic exclusive rename is unavailable on this libc") from error
        rename.argtypes = (ctypes.c_int, ctypes.c_char_p, ctypes.c_int,
                           ctypes.c_char_p, ctypes.c_uint)
        rename.restype = ctypes.c_int
        result = rename(-100, os.fsencode(source), -100, os.fsencode(destination), 1)
    else:
        raise RunnerError("No atomic exclusive rename implementation for this platform")
    if result:
        code = ctypes.get_errno()
        if code == errno.EEXIST:
            raise RunnerError("Clone destination appeared during copying; it was preserved")
        raise RunnerError("Atomic exclusive clone publication failed: " + os.strerror(code))


def clone_prefix(args, engine):
    source = absolute(args.source)
    destination = absolute(args.destination)
    verify_prefix(engine, source)
    if destination.exists():
        raise RunnerError("Clone destination must not exist")
    if source == destination or source in destination.parents or destination in source.parents:
        raise RunnerError("Prefixes must not be nested inside one another")
    if not destination.parent.is_dir():
        raise RunnerError("Create the clone destination's parent directory first")
    if not args.allow_full_copy:
        if platform.system() != "Darwin":
            raise RunnerError("APFS clone mode requires macOS; full-copy fallback is opt-in")
        if source.stat().st_dev != destination.parent.stat().st_dev:
            raise RunnerError("APFS clones require the same volume; full-copy fallback is opt-in")
    if args.dry_run:
        print(json.dumps({"source": str(source), "destination": str(destination),
                          "mode": "full-copy" if args.allow_full_copy else "APFS clone",
                          "quiescence_required": True}, indent=2))
        return 0
    with locked(source):
        quiescent(engine, source, args.wait_timeout)
        # Copy into a private staging directory; the requested destination appears only on success.
        holder = Path(tempfile.mkdtemp(prefix=".zen-clone-", dir=destination.parent))
        temporary = holder / "prefix"
        try:
            if args.allow_full_copy:
                shutil.copytree(source, temporary, symlinks=True)
            else:
                result = subprocess.run(["/bin/cp", "-cR", str(source), str(temporary)], check=False)
                if result.returncode:
                    raise RunnerError("Copy-on-write clone failed; no automatic full-copy fallback")
            write_marker(temporary, metadata(engine))
            publish_directory_no_replace(temporary, destination)
        finally:
            shutil.rmtree(holder)
    return 0


def parser():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--engine", required=True, help="Absolute path to a pinned engine JSON manifest")
    sub = p.add_subparsers(dest="operation", required=True)
    sub.add_parser("check", help="Verify the manifest and both executable hashes")
    init = sub.add_parser("init")
    init.add_argument("--prefix", required=True)
    init.add_argument("--dry-run", action="store_true")
    for name, item in (("launch", "exe"), ("install-msi", "msi")):
        command = sub.add_parser(name)
        command.add_argument("--prefix", required=True)
        command.add_argument("--" + item, required=True)
        command.add_argument("--profile")
        command.add_argument("--cwd", help="Existing absolute working directory; defaults to executable/installer parent")
        command.add_argument("--wait-for-exit", action="store_true",
                             help="After invocation, wait for all Wine activity in this prefix while holding its lock; preserve any foreground error")
        command.add_argument("--dry-run", action="store_true")
        command.add_argument("arguments", nargs=argparse.REMAINDER,
                             help="Use -- before the target application's own arguments")
    clone = sub.add_parser("clone")
    clone.add_argument("--source", required=True)
    clone.add_argument("--destination", required=True)
    clone.add_argument("--wait-timeout", type=float, default=5.0)
    clone.add_argument("--allow-full-copy", action="store_true")
    clone.add_argument("--dry-run", action="store_true")
    return p


def main(argv=None):
    args = parser().parse_args(argv)
    try:
        engine = Engine(args.engine)
        if args.operation == "check":
            print(json.dumps({"engine_id": engine.identity, "version": engine.data["version"],
                              "manifest_sha256": engine.fingerprint, "hashes_verified": True}))
            return 0
        if args.operation == "init":
            return init_prefix(args, engine)
        if args.operation in {"launch", "install-msi"}:
            return launch(args, engine, args.operation == "install-msi")
        if args.wait_timeout <= 0:
            raise RunnerError("wait-timeout must be positive")
        return clone_prefix(args, engine)
    except (RunnerError, OSError) as error:
        print("zen-run: " + str(error), file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
