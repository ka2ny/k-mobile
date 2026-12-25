"""The iPhone build's toolchain and its one dependency are pinned, and a failed xcodebuild fails its own step.

Runs on Linux (no Xcode needed): python3 -m pytest -q tests/test_build_pins.py
"""
import json
import pathlib
import re
import subprocess
import sys
import textwrap

ROOT = pathlib.Path(__file__).resolve().parent.parent


def read(rel):
    return (ROOT / rel).read_text()


def test_codemagic_pins_xcode():
    m = re.search(r"^\s*xcode:\s*(\S+)", read("codemagic.yaml"), re.M)
    assert m and re.fullmatch(r"\d+\.\d+(\.\d+)?", m.group(1)), m and m.group(1)


def test_xcodegen_is_one_release():
    assert "brew install xcodegen" not in read("codemagic.yaml")
    assert "ios/tools/xcodegen.sh" in read("codemagic.yaml")
    assert re.search(r"^XCODEGEN_VERSION=\d+\.\d+\.\d+$", read("ios/tools/xcodegen.sh"), re.M)


def test_espprovision_is_an_exact_version():
    spec = read("ios/project.yml")
    block = spec.split("ESPProvision:", 1)[1].split("targets:", 1)[0]
    assert re.search(r'exactVersion:\s*"\d+\.\d+\.\d+"', block), block
    assert "from:" not in block


def test_every_xcodebuild_pipe_fails_its_step():
    for step in re.split(r"\n\s*- name:", read("codemagic.yaml")):
        if "xcodebuild" in step and re.search(r"\| *(tee|tail)", step):
            assert "pipefail" in step, f"a step pipes xcodebuild without pipefail:\n{step}"


def test_the_pipeline_runs_the_unit_tests():
    assert "KHoleTests" in read("ios/project.yml")
    assert re.search(r"xcodebuild [^|]*CODE_SIGNING_ALLOWED=NO test\b", read("codemagic.yaml"))


def test_the_simulator_is_the_newest_iphone_pro():
    """The picker in codemagic.yaml, over a simctl list with one name on two iOS versions."""
    code = textwrap.dedent(re.search(r"python3 -c '\n(.*?)'\)", read("codemagic.yaml"), re.S).group(1))
    phone = lambda name, udid: {"name": name, "udid": udid}
    devices = {"com.apple.CoreSimulator.SimRuntime.iOS-18-5": [phone("iPhone 16 Pro", "new"), phone("iPhone 16 Pro Max", "max")],
               "com.apple.CoreSimulator.SimRuntime.iOS-17-5": [phone("iPhone 16 Pro", "old")],
               "com.apple.CoreSimulator.SimRuntime.watchOS-11-5": [phone("Apple Watch", "watch")]}
    r = subprocess.run([sys.executable, "-c", code], input=json.dumps({"devices": devices}), capture_output=True, text=True)
    assert r.stdout == "new\n", r.stderr
