"""Every word the app, its widgets and the Share Sheet show is in each language's table, with the same places
for its values. Runs on Linux: python3 -m pytest -q tests/test_words.py
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
TABLES = ROOT / "ios/Shared/Localization"
LANGUAGES = {"en", "de", "es", "fr", "it", "pt-BR", "tr"}        # k-hole's own (k-flow-os scripts/i18n.py)
# SwiftUI looks these literals up by itself; String(localized:) does it for the rest
SHOWN = re.compile(r'(?:\b(?:Text|Button|Label|SecureField|TextField|alert|navigationTitle|configurationDisplayName|description)\('
                   r'|String\(localized: |\? |: )"((?:[^"\\]|\\\((?:[^()]|\([^()]*\))*\)|\\.)*)"')
NOT_WORDS = re.compile(r"^(%@|%lld|%%|[^a-z])*$|^%\S+ [gt]b$")        # values, symbols, sizes
NAMES = {"k-hole", "k-chain"}


def shown():
    """The literals a person reads, as SwiftUI's keys (an Int is %lld, anything else %@)."""
    found = set()
    for f in (ROOT / "ios").rglob("*.swift"):
        if "Tests" in str(f):
            continue
        for line in f.read_text().splitlines():
            line = line.split(" // ")[0]
            if line.lstrip().startswith("//") or not re.search(r"Text\(|Button|Label\(|SecureField|TextField|alert\(|localized:|displayName|DisplayName|\.description\(", line):
                continue
            for s in SHOWN.findall(line):
                key = re.sub(r"\\\((?:needs|b\.level|Int\([^()]*\([^()]*\)\)|Int\([^()]*\))\)", "%lld", s.replace("%", "%%") if "\\(" in s else s)
                key = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "%@", key)
                found.add(key)
    return {k for k in found if not NOT_WORDS.match(k) and k not in NAMES and " " in k or k in WORDS}


# single words and symbols look alike in the source: the single words are named here
WORDS = {"agents", "charging", "free", "cancel", "connect", "close", "join", "done"}


def table(path):
    return dict(re.findall(r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$', path.read_text(), re.M))


def test_every_language_has_every_word():
    want = shown()
    assert len(want) > 40, sorted(want)
    assert {p.name.removesuffix(".lproj") for p in TABLES.iterdir()} == LANGUAGES
    for lang in LANGUAGES:
        have = table(TABLES / f"{lang}.lproj/Localizable.strings")
        assert set(have) == want, (lang, "missing", sorted(want - set(have)), "unused", sorted(set(have) - want))
        for key, words in have.items():
            assert sorted(re.findall(r"%(?:lld|@)", key)) == sorted(re.findall(r"%(?:lld|@)", words)), (lang, key)
            assert words == words.lower() and not words.endswith(" "), (lang, words)


def test_the_permission_sentences_are_translated():
    spec = (ROOT / "ios/project.yml").read_text()
    want = dict(re.findall(r'^ +(NS\w+UsageDescription): "([^"]+)"', spec, re.M))
    assert want
    for lang in LANGUAGES:
        have = {k: v for k, v in re.findall(r'^(NS\w+) = "([^"]+)";$', (TABLES / f"{lang}.lproj/InfoPlist.strings").read_text(), re.M)}
        assert set(have) == set(want), lang
        assert lang != "en" or have == want
        assert all(v == v.lower() for v in have.values()), lang


if __name__ == "__main__":
    print("\n".join(sorted(shown())))
