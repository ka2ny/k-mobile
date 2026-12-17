"""The iPhone build's toolchain and its one dependency are pinned, and a failed xcodebuild fails its own step.

Runs on Linux (no Xcode needed): python3 -m pytest -q tests/test_build_pins.py
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent


def read(rel):
    return (ROOT / rel).read_text()


def test_codemagic_pins_xcode():
    m = re.search(r"^\s*xcode:\s*(\S+)", read("codemagic.yaml"), re.M)
    assert m and re.fullmatch(r"\d+\.\d+(\.\d+)?", m.group(1)), m and m.group(1)


def test_github_workflow_pins_xcode_and_fails_without_it():
    wf = read(".github/workflows/ios.yml")
    m = re.search(r"xcode-select -s /Applications/Xcode_(\d+\.\d+)\.app(.*)", wf)
    assert m, "the workflow selects no Xcode version"
    assert "|| true" not in m.group(2)
    cm = re.search(r"^\s*xcode:\s*(\S+)", read("codemagic.yaml"), re.M)
    assert m.group(1) == cm.group(1), "both pipelines build with one Xcode"


def test_xcodegen_is_one_release():
    for rel in ("codemagic.yaml", ".github/workflows/ios.yml"):
        assert "brew install xcodegen" not in read(rel), rel
        assert "ios/tools/xcodegen.sh" in read(rel), rel
    assert re.search(r"^XCODEGEN_VERSION=\d+\.\d+\.\d+$", read("ios/tools/xcodegen.sh"), re.M)


def test_espprovision_is_an_exact_version():
    spec = read("ios/project.yml")
    block = spec.split("ESPProvision:", 1)[1].split("targets:", 1)[0]
    assert re.search(r'exactVersion:\s*"\d+\.\d+\.\d+"', block), block
    assert "from:" not in block


def test_every_xcodebuild_pipe_fails_its_step():
    for rel in ("codemagic.yaml", ".github/workflows/ios.yml"):
        steps = re.split(r"\n\s*- (?:name|uses):", read(rel))
        for step in steps:
            if "xcodebuild" in step and re.search(r"\| *(tee|tail)", step):
                assert "pipefail" in step, f"{rel}: a step pipes xcodebuild without pipefail:\n{step}"


def test_both_pipelines_run_the_unit_tests():
    assert "KHoleTests" in read("ios/project.yml")
    for rel in ("codemagic.yaml", ".github/workflows/ios.yml"):
        assert re.search(r"xcodebuild [^|]*CODE_SIGNING_ALLOWED=NO test\b", read(rel)), rel
