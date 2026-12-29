#!/usr/bin/env python3
"""Exercise production Settings composition/socket IPC with isolated, declared service fixtures."""
import argparse
import hashlib
import importlib.util
import json
import math
from pathlib import Path
import signal
import os
import plistlib
import pty
import select
import shutil
import uuid
import subprocess
import time

from probe_support import command, footprint, graph, interrupted, stop, wait_file


def wait_closed(root, host, timeout=20):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if host.poll() is not None:
            raise RuntimeError("Owner exited with helper")
        status = json.loads((root / "host-status.json").read_text())
        if status["helperPID"] == 0 and status["subscriptions"] == 0 and not status["endpointDirectory"]:
            return status
        time.sleep(0.1)
    raise RuntimeError("Helper/subscription did not stop")


def validate_readiness(ready, status):
    if (ready.get("fullSettings") is not True or ready.get("frames", 0) < 1
            or ready.get("pid", 0) <= 0 or ready["pid"] != status["helperPID"]):
        raise RuntimeError("Incomplete/mismatched helper readiness")
    dimensions = [ready.get("viewportWidth", 0), ready.get("viewportHeight", 0)]
    if (ready.get("assetLoads") != 1 or ready.get("projectedCorners") != 4
            or any(not isinstance(value, (int, float)) or not math.isfinite(value) or value <= 0 for value in dimensions)):
        raise RuntimeError("Missing loaded renderer viewport/four-corner projection")


def validate_owner_loss(root, expected_digest):
    rejection = json.loads((root / "owner-loss-rejection.json").read_text())
    if not all(rejection.get(key) is True for key in ("saveRejected", "confirmRejected", "disconnected")):
        raise RuntimeError("Missing unavailable-owner save rejection")
    if hashlib.sha256((root / "config.json").read_bytes()).hexdigest() != expected_digest:
        raise RuntimeError("Unavailable-owner helper wrote configuration")
    return rejection


def validate_ring_dismissal(proof):
    required = ("oldCallbackObserved", "newSessionPreserved", "newDismissalCompleted", "newSessionReleased")
    if not all(proof.get(key) is True for key in required):
        raise RuntimeError("Incomplete actual controller dismissal proof")
    return proof


def prepare_cli_bundle(root, app, executable):
    destination = root / "cli/Spira.app"
    for path in ("Contents/Helpers/spira", "Contents/Info.plist", "Contents/Resources/SpiraBuildIdentity.json"):
        target = destination / path; target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(app / path, target)
    shutil.copytree(app / "Contents/Resources/CLI", destination / "Contents/Resources/CLI")
    owner = destination / "Contents/MacOS/Spira"; owner.parent.mkdir(parents=True)
    owner.symlink_to(executable)
    return destination / "Contents/Helpers/spira"


def verify_cli_lifecycle(root, cli, author_packages):
    """Real bundled CLI + production transaction service; every byte belongs to this fixture."""
    journal = []
    def call(*args, code=0, cancel=False):
        command_line = [str(cli), *map(str, args), "--json"]
        if cancel:
            master, slave = pty.openpty()
            process = subprocess.Popen(command_line, stdin=slave, stderr=slave, stdout=subprocess.PIPE)
            os.close(slave)
            try:
                prompt = b""; deadline = time.monotonic() + 15
                while b"Apply these changes?" not in prompt:
                    if time.monotonic() > deadline or process.poll() is not None:
                        raise RuntimeError("CLI confirmation did not arrive")
                    if select.select([master], [], [], 0.2)[0]: prompt += os.read(master, 65536)
                os.write(master, b"n\n")
                stdout, _ = process.communicate(timeout=15)
            finally:
                if process.poll() is None: process.kill(); process.wait()
                os.close(master)
            output, status = stdout.decode(), process.returncode
        else:
            result = subprocess.run(command_line, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=20)
            output, status = result.stdout, result.returncode
        value = json.loads(output)
        journal.append({"arguments": list(map(str,args)), "exitCode": status, "result": value})
        if status != code: raise RuntimeError("CLI failed: " + str(args) + ": " + output[:2000])
        return value
    def disk(): return (root / "config.json").read_bytes()
    def config(): return json.loads(disk())
    def profile(bundle=None): return next(p for p in config()["profiles"] if p.get("bundleIdentifier") == bundle)
    def binding(bundle, edge): return profile(bundle)["edges"][edge]["settings"]
    def batch(operations):
        revision = call("app", "status")["revision"]
        path = root / "cli-batch.json"
        path.write_text(json.dumps({"controlProtocolVersion": 11, "baseRevision": revision, "operations": operations}))
        planned = call("config", "plan", "--input", path)
        result = call("config", "apply", "--plan", planned["data"]["planID"], "--expected-revision", revision, "--request-id", str(uuid.uuid4()))
        if result.get("commitState") != "committed": raise RuntimeError("CLI write not acknowledged")
        return result
    def apply(starter, *target, preview=False, cancel=False):
        gesture = "shuttle" if starter == "resolve-shuttle" else starter
        return call("gesture", "apply", "--package-id", "org.example.init-" + starter,
                    "--gesture-id", gesture, *target, *(["--preview"] if preview else []), code=3 if cancel else 0, cancel=cancel)
    try:
        imported = []
        for starter in ("window-halves", "window-dial", "volume", "resolve-shuttle"):
            source = root / ("cli-author-" + starter); packed = root / ("cli-author-" + starter + ".json")
            scope = ["--app-bundle-id", "com.blackmagic-design.DaVinciResolve"] if starter == "resolve-shuttle" else ["--universal"]
            arrangement = ["--with-configuration"] if starter == "window-halves" else []
            call("extension", "init", source, "--starter", starter, "--name", "Author " + starter,
                 "--id", "org.example.init-" + starter, "--author", "Example", "--license", "MIT", *scope, *arrangement, "--non-interactive")
            call("extension", "validate", source); call("extension", "pack", source, "--output", packed)
            payload = json.loads(packed.read_text())
            if payload != json.loads((author_packages / ("init-" + starter + ".json")).read_text()):
                raise RuntimeError("Clean SDK and bundled CLI authoring differ: " + starter)
            batch([{"id": "source", "type": "package.import", "package": payload}]); imported.append(payload)
        baseline = disk()
        apply("window-halves", "--global", "--edge", "top", preview=True)
        apply("window-halves", "--app", "Fixture Editor", "--edge", "bottom", cancel=True)
        if disk() != baseline or any(p.get("bundleIdentifier") == "org.example.TuningEditor" for p in config()["profiles"]):
            raise RuntimeError("CLI preview/cancel created settings")
        apply("window-halves", "--global", "--edge", "top")
        apply("window-halves", "--app", "Fixture Editor", "--edge", "bottom")
        apply("window-dial", "--app", "Fixture Editor", "--dial")
        apply("volume", "--global", "--edge", "bottom")
        call("gesture", "set", "--global", "--edge", "bottom", "--speed", "1.5", "--neutral-distance", "0.18", "--arming-seconds", "0.27", "--haptic-enabled", "false", "--freeze-pointer", "false")
        tuned = binding(None, "bottom")
        apply("volume", "--global", "--edge", "bottom")
        if binding(None,"bottom")["tuning"] != tuned["tuning"]: raise RuntimeError("Same route reset tuning")
        call("gesture", "inherit", "--app", "Fixture Editor", "--edge", "bottom")
        apply("volume", "--app", "Fixture Editor", "--edge", "bottom")
        captured = binding("org.example.TuningEditor", "bottom")
        if captured["tuning"] != tuned["tuning"] or captured["triggerSize"] != tuned["triggerSize"]: raise RuntimeError("Global input capture/edge size differs")
        call("gesture", "set", "--global", "--edge", "bottom", "--speed", "2")
        if binding("org.example.TuningEditor","bottom") != captured: raise RuntimeError("Local owner followed Global edits")
        call("gesture", "disable", "--app", "Fixture Editor", "--edge", "bottom")
        apply("volume", "--app", "Fixture Editor", "--edge", "bottom")
        if profile("org.example.TuningEditor")["edges"]["bottom"]["mode"] != "disabled": raise RuntimeError("Disabled owner enabled on replace")
        call("gesture", "inherit", "--app", "Fixture Editor", "--edge", "bottom")
        if profile("org.example.TuningEditor")["edges"].get("bottom") != {"mode":"inherit"}: raise RuntimeError("Return to Global retained local data")
        resolve = ["--app", "Fixture Resolve", "--edge", "top"]
        apply("volume", *resolve)
        call("gesture", "set", *resolve, "--speed", "1.5", "--neutral-distance", "0.19", "--arming-seconds", "0.27", "--haptic-enabled", "false", "--freeze-pointer", "false")
        apply("resolve-shuttle", *resolve)
        shuttle = binding("com.blackmagic-design.DaVinciResolve", "top")
        if shuttle["tuning"] != {"fullRangeDistance":0.25,"neutralDistance":0.1} or shuttle["armingSeconds"] != 0.27:
            raise RuntimeError("Cross-route defaults/common input differ")
        baseline = disk()
        call("gesture", "apply", "--package-id", "org.example.init-resolve-shuttle", "--gesture-id", "shuttle", "--global", "--edge", "top", code=1)
        if disk() != baseline: raise RuntimeError("Restricted Shuttle wrote Global")
        call("gesture", "set", *resolve, "--speed", "1.5", "--neutral-distance", "0.19")
        tuned = binding("com.blackmagic-design.DaVinciResolve", "top")
        apply("resolve-shuttle", *resolve)
        if binding("com.blackmagic-design.DaVinciResolve","top")["tuning"] != tuned["tuning"]: raise RuntimeError("Shuttle reapplication reset input")
        before = binding("com.blackmagic-design.DaVinciResolve", "top")
        call("gesture", "set", *resolve, "--speed", "2.2", "--neutral-distance", "0.10")
        expected = {**before,"tuning":{"fullRangeDistance":0.25,"neutralDistance":0.1}}
        if binding("com.blackmagic-design.DaVinciResolve","top") != expected: raise RuntimeError("Reset changed more than tuning pair")
        apply("volume", *resolve); apply("resolve-shuttle", *resolve)
        if binding("com.blackmagic-design.DaVinciResolve","top")["tuning"] != expected["tuning"]: raise RuntimeError("Route history survived")
        package = imported[0]; package["manifest"]["version"] = "1.1.0"
        package["manifest"]["operations"][0]["configuration"]["command"] = "maximize"
        personal = config()["profiles"]
        batch([{"id":"update","type":"package.update","package":package}])
        if config()["profiles"] != personal: raise RuntimeError("Source update replaced personal settings")
        parts = root / "cli-parts.json"; parts.write_text('{"top":"replace"}')
        for target, bundle in ((["--global"],None),(["--app","Fixture Editor"],"org.example.TuningEditor")):
            args = ("package","apply-configuration","--package-id",package["manifest"]["id"],"--configuration-id","workspace","--parts",parts,*target)
            baseline = disk();call(*args,"--preview");call(*args,code=3,cancel=True)
            if disk()!=baseline: raise RuntimeError("Adoption preview/cancel wrote settings")
            previous = config()["profiles"]; call(*args)
            current = config()["profiles"]
            for old in previous:
                new=next(p for p in current if p["id"]==old["id"])
                if old.get("bundleIdentifier") != bundle:
                    if old!=new: raise RuntimeError("Adoption replaced another App")
                else:
                    old= dict(old);new=dict(new);old["edges"]=dict(old["edges"]);new["edges"]=dict(new["edges"])
                    old["edges"].pop("top",None);new["edges"].pop("top",None)
                    if old!=new: raise RuntimeError("Adoption replaced an unselected part")
            if binding(bundle,"top")["origin"]["packageVersion"]!="1.1.0": raise RuntimeError("Selected part did not adopt new content")
        personal=config()["profiles"]
        for package in imported: batch([{"id":"remove","type":"package.remove","packageID":package["manifest"]["id"]}])
        if config()["profiles"]!=personal: raise RuntimeError("Source removal replaced personal settings")
        return {"cleanSDKParity":True,"previewAndTTYCancellation":True,"newAppAndGlobalApplied":True,
                "sameRouteRetained":True,"crossRouteDefaults":True,"globalCaptureIndependent":True,"disabledStateRetained":True,
                "returnToGlobal":True,"selectiveReset":True,"restrictedShuttleRejectedGlobal":True,
                "sourceLifecyclePreserved":True,"selectedAdoptionOnly":True,"calls":len(journal)}
    finally:
        (root / "cli-lifecycle.json").write_text(json.dumps(journal, indent=2)+"\n")


def run(args):
    root = args.evidence.resolve()
    root.mkdir(parents=True, exist_ok=False)
    original = args.host.resolve()
    local = root / original.name
    command(["ditto", str(original), str(local)], root / "copy-product.txt")
    args.host = local
    result_source = str(original)
    spec = importlib.util.spec_from_file_location("heap_inspector", Path(__file__).resolve().with_name("inspect_heap.py"))
    inspector = importlib.util.module_from_spec(spec); spec.loader.exec_module(inspector)
    host = None
    result = {"sourceProduct": result_source, "schemaVersion": 2, "environment": "signed-release-full-settings-service-fixtures", "cycles": [],
              "limits": "Uses production Settings views, launcher and authenticated private socket with temporary configuration/defaults, "
                        "synthetic input and Canvas-style offscreen rendering. No real permissions, hardware/provider execution, "
                        "notarization or installed update acceptance. Footprints are rounded process observations."}
    try:
        command(["codesign", "--verify", "--deep", "--strict", str(args.host)], root / "signature.txt")
        command(["codesign", "-d", "--verbose=4", str(args.host)], root / "identity.txt")
        helper_app = args.host / "Contents/Helpers/SpiraSettingsValidation.app"
        command(["codesign", "--verify", "--deep", "--strict", str(helper_app)], root / "helper-signature.txt")
        executable = args.host / "Contents/MacOS/SpiraSettingsIntegrationHost"
        helper = helper_app / "Contents/MacOS/SpiraSettingsValidation"
        result["executables"] = {name: {"path": str(path), "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
                                 for name, path in (("host", executable), ("helper", helper))}
        cli = prepare_cli_bundle(root, args.cli_app.resolve(), executable)
        result["cli"] = {"path": str(cli), "sha256": hashlib.sha256(cli.read_bytes()).hexdigest()}
        with (root / "host.log").open("w") as log:
            host = subprocess.Popen([str(executable), "--evidence", str(root)], stdout=log, stderr=subprocess.STDOUT)
            result["host"] = wait_file(root / "host-ready.json", host)
            result["cliLifecycle"] = verify_cli_lifecycle(root, cli, args.author_packages.resolve())
            result["baseline"] = graph(host.pid, root / "host-cold", inspector)
            if result["baseline"]["sharedEngineObjects"] or result["baseline"]["driverTextures"]:
                raise RuntimeError("Owner initialized graphics")
            for index in range(args.cycles + 1):
                folder = root / f"cycle-{index:02d}"; folder.mkdir()
                for name in ("helper-ready.json", "helper-saved.json", "failure.json", "close"):
                    (root / name).unlink(missing_ok=True)
                if index == 1: (root / "package-lifecycle").touch()
                before = hashlib.sha256((root / "config.json").read_bytes()).hexdigest()
                (root / "open").touch()
                ready = wait_file(root / "helper-ready.json", host, timeout=45)
                status = json.loads((root / "host-status.json").read_text())
                validate_readiness(ready, status)
                if index > 1 and ready["revision"] != result["cycles"][-1]["save"]["revision"]:
                    raise RuntimeError("Relaunch lost the acknowledged revision")
                pid = ready["pid"]
                endpoint = Path(status["endpointDirectory"])
                main_bytes = footprint(host.pid, folder / "host-open-vmmap.txt")
                helper_bytes = footprint(pid, folder / "helper-open-vmmap.txt")
                row = {"index": index, "helperPID": pid, "ready": ready, "hostOpenBytes": main_bytes,
                       "helperOpenBytes": helper_bytes, "combinedOpenBytes": main_bytes + helper_bytes}
                if index == 0:
                    # PID comes from this host's owned launcher and its signed helper readiness.
                    os.kill(pid, signal.SIGKILL)
                    wait_closed(root, host)
                    if hashlib.sha256((root / "config.json").read_bytes()).hexdigest() != before:
                        raise RuntimeError("Crash changed configuration")
                    row["crashPreservedConfiguration"] = True
                else:
                    if index in (1, args.cycles):
                        row["heap"] = graph(pid, folder / "helper-open", inspector)
                        if not all(row["heap"]["uiObjects"].values()) or row["heap"]["sharedEngineObjects"] < 1:
                            raise RuntimeError("Full Settings/renderer objects missing")
                    (root / "close").touch()
                    wait_file(root / "helper-saved.json", host, timeout=60)
                    wait_closed(root, host)
                    if index == 1:
                        result["packageLifecycle"] = json.loads((root / "package-lifecycle.json").read_text())
                        required = ("preparedWithoutWrite", "missingProfileCreatedOnConfirm", "appAndGlobalApplied", "staleReviewRejected",
                                    "updatePreservedPersonalSettings", "selectedReplacementOnly", "removalPreservedPersonalSettings")
                        if not all(result["packageLifecycle"].get(key) is True for key in required):
                            raise RuntimeError("Incomplete App package lifecycle proof")
                        tuning = result["packageLifecycle"].get("inputTuning", {})
                        required_tuning = ("candidateReadbackParity", "prepareAndCancelNoWrite", "globalCaptureIndependent", "sameRouteRetained", "crossRouteDefaults", "disabledStateRetained", "sharedSizeStillInherited", "globalEditRejectedStaleReview", "concurrentProfileRequiresFreshReview", "shuttleEditorNeutralSaved", "manualModeSwitch", "selectiveReset", "returnToGlobal")
                        if not all(tuning.get(key) is True for key in required_tuning):
                            raise RuntimeError("Incomplete App input tuning proof")
                    row["save"] = json.loads((root / "helper-saved.json").read_text())
                    if not all(row["save"][key] for key in ("staleRejected", "invalidRejected", "unsubscribeVerified")):
                        raise RuntimeError("Missing mutation/subscription checks")
                    if json.loads((root / "config.json").read_text()) != row["save"]["configuration"]:
                        raise RuntimeError("Disk/readback mismatch")
                if endpoint.exists():
                    raise RuntimeError("Launcher endpoint directory survived helper exit")
                row["hostClosedBytes"] = footprint(host.pid, folder / "host-closed-vmmap.txt")
                for name in ("helper-ready.json", "helper-saved.json", "failure.json"):
                    if (root / name).exists(): (root / name).rename(folder / name)
                result["cycles"].append(row)
                print(f"Full Settings {index}/{args.cycles}: exited; owner {row['hostClosedBytes']/1024**2:.1f} MiB", flush=True)
            result["hostFinalHeap"] = graph(host.pid, root / "host-final", inspector)
            final = result["hostFinalHeap"]
            if (final["pid"], final["launchTime"]) != (result["baseline"]["pid"], result["baseline"]["launchTime"]):
                raise RuntimeError("Owner lifetime changed")
            if final["sharedEngineObjects"] or final["driverTextures"] or any(final["uiObjects"].values()):
                raise RuntimeError("Owner retained Settings/graphics")
            result["cooldown"] = []
            started = time.monotonic()
            for seconds in (10, 30, 60):
                time.sleep(max(0, seconds - (time.monotonic() - started)))
                value = footprint(host.pid, root / f"host-closed-{seconds}s-vmmap.txt")
                result["cooldown"].append({"seconds": seconds, "hostBytes": value})
                print(f"Cooldown {seconds}s: {value/1024**2:.1f} MiB", flush=True)
            result["hostGrowthBytesRounded"] = max(row["hostBytes"] for row in result["cooldown"]) - result["baseline"]["footprintBytesRounded"]
            if result["hostGrowthBytesRounded"] > 16 * 1024**2:
                raise RuntimeError("Owner exceeded provisional 16 MiB growth gate")
            (root / "ring-dismissal-probe").touch()
            result["ringDismissal"] = validate_ring_dismissal(wait_file(root / "ring-dismissal.json", host, timeout=10))
            # Real connection invalidation: a loaded helper must exit when its owner stops.
            (root / "close").unlink(missing_ok=True); (root / "helper-ready.json").unlink(missing_ok=True)
            (root / "owner-loss-rejection.json").unlink(missing_ok=True)
            saved_digest = hashlib.sha256((root / "config.json").read_bytes()).hexdigest()
            (root / "open").touch(); ready = wait_file(root / "helper-ready.json", host, timeout=45)
            validate_readiness(ready, json.loads((root / "host-status.json").read_text()))
            host.kill(); host.wait(timeout=15)
            deadline = time.monotonic() + 15
            while time.monotonic() < deadline:
                try: os.kill(ready["pid"], 0)
                except ProcessLookupError: break
                time.sleep(0.1)
            else: raise RuntimeError("Helper survived owner termination")
            result["ownerLossRejection"] = validate_owner_loss(root, saved_digest)
            result["unavailableOwnerRejected"] = True
            result["ownerLossReleasedHelper"] = True
            result["passed"] = True
    except BaseException as error:
        result["passed"] = False; result["failure"] = str(error); raise
    finally:
        if host is not None and host.poll() is None:
            (root / "stop-owner").touch()
            try: host.wait(timeout=5)
            except subprocess.TimeoutExpired: stop(host)
        if host is not None and host.poll() is not None and result.get("host", {}).get("controlEndpoint"):
            endpoint = Path(result["host"]["controlEndpoint"])
            expected = Path("/tmp") / ("spira-control-" + str(os.getuid())) / (hashlib.sha256(str(root / "cli/Spira.app").encode()).hexdigest()[:20] + ".sock")
            if endpoint != expected: raise RuntimeError("Unexpected fixture control endpoint")
            endpoint.unlink(missing_ok=True)
            result["controlEndpointRemoved"] = not endpoint.exists()
        (root / "analysis.json").write_text(json.dumps(result, indent=2) + "\n")
        (root / "run-status.txt").write_text("passed\n" if result.get("passed") else "failed\n")


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, interrupted)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", required=True, type=Path)
    parser.add_argument("--cli-app", required=True, type=Path)
    parser.add_argument("--author-packages", required=True, type=Path)
    parser.add_argument("--evidence", required=True, type=Path)
    parser.add_argument("--cycles", type=int, default=20)
    args = parser.parse_args()
    if args.cycles < 2: parser.error("At least two cycles required")
    run(args)
