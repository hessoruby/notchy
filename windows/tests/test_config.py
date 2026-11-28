"""Settings normalisation: a hand-edited config.json must never crash Notchy."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from notchy.config import DEFAULTS, normalize  # noqa: E402


def test_empty_file_gets_every_default():
    assert normalize({}) == normalize(DEFAULTS)
    assert normalize(None)["position"]["anchor"] == "center"


def test_unknown_keys_are_kept():
    out = normalize({"myOwnKey": 1, "position": {"futureOption": True}})
    assert out["myOwnKey"] == 1
    assert out["position"]["futureOption"] is True


def test_wrong_types_fall_back_to_defaults():
    out = normalize({"appearance": {"pillHeight": "tall", "glass": "yes"}, "tabs": "nook"})
    assert out["appearance"]["pillHeight"] == DEFAULTS["appearance"]["pillHeight"]
    assert out["appearance"]["glass"] is DEFAULTS["appearance"]["glass"]
    assert out["tabs"] == DEFAULTS["tabs"]


def test_numbers_are_clamped_and_bools_are_not_numbers():
    out = normalize({"appearance": {"pillHeight": 500, "pillRadius": -3}, "position": {"offsetY": True}})
    assert out["appearance"]["pillHeight"] == 56
    assert out["appearance"]["pillRadius"] == 0
    assert out["position"]["offsetY"] == DEFAULTS["position"]["offsetY"]


def test_bad_anchor_and_links_are_cleaned():
    links = [{"name": "ok", "url": "https://example.org"}, {"name": "no target"}, "junk"] + \
        [{"name": str(i), "command": "true"} for i in range(5)]
    out = normalize({"position": {"anchor": "top"}, "links": links})
    assert out["position"]["anchor"] == "center"
    assert len(out["links"]) == 4
    assert out["links"][0]["name"] == "ok"
    assert all("url" in link or "command" in link for link in out["links"])
