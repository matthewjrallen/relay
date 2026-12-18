import importlib.util
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

spec = importlib.util.spec_from_file_location("appcast", Path("scripts/appcast.py"))
appcast = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = appcast
spec.loader.exec_module(appcast)


def item(tag, build, prerelease=False):
    return appcast.Item(tag, build, prerelease, ET.Element("item"))


class ReleaseTests(unittest.TestCase):
    def test_https_appcast_route(self):
        target = appcast.CUSTOM_SITE + "appcast.xml"
        with patch.object(appcast.subprocess, "run") as run:
            run.return_value.stdout = "200 " + target
            appcast.require_https_feed_route()
            command = run.call_args.args[0]
            self.assertEqual(command[1], "--disable")
            self.assertEqual(command[command.index("--proto-redir") + 1], "=https")
            run.return_value.stdout = "404 " + target
            with self.assertRaisesRegex(ValueError, "404"):
                appcast.require_https_feed_route()
            appcast.require_https_feed_route(allow_missing=True)
            run.return_value.stdout = "500 " + target
            with self.assertRaisesRegex(ValueError, "500"):
                appcast.require_https_feed_route(allow_missing=True)
            run.return_value.stdout = "200 https://example.com/appcast.xml"
            with self.assertRaisesRegex(ValueError, "Unexpected final appcast URL"):
                appcast.require_https_feed_route()
            run.side_effect = subprocess.CalledProcessError(1, command)
            with self.assertRaises(subprocess.CalledProcessError):
                appcast.require_https_feed_route(allow_missing=True)

    def test_version_order(self):
        releases = [item("v1.9.0", 2), item("v1.0.0", 1), item("v1.10.0", 3, True)]
        self.assertEqual([x.tag for x in appcast.ordered(releases)], ["v1.10.0", "v1.9.0", "v1.0.0"])
        for invalid in ["v0.9.0", "v1.00.1", "1.0.0", "v1.2.3-beta"]:
            with self.assertRaises(ValueError):
                appcast.version(invalid)

    def test_initial_stable_and_monotonic_builds(self):
        with self.assertRaises(ValueError):
            appcast.ordered([item("v1.0.0", 1, True)])
        with self.assertRaises(ValueError):
            appcast.ordered([item("v1.0.0", 3), item("v1.1.0", 2)])
        with self.assertRaises(ValueError):
            appcast.ordered([item("v1.0.0", 1), item("v1.0.0", 2)])

    def test_stable_download_survives_prerelease(self):
        stable, beta = item("v1.0.0", 1), item("v1.1.0", 2, True)
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / "site"
            appcast.render_website(output, [beta, stable])
            page = (output / "index.html").read_text()
            self.assertIn(f'href="{stable.dmg}"', page)
            self.assertIn(f'href="{beta.dmg}"', page)

    def test_ad_hoc_signing_disclosure(self):
        stable = item("v1.0.0", 1)
        stable.distribution = "ad-hoc"
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / "site"
            appcast.render_website(output, [stable])
            page = (output / "index.html").read_text()
            self.assertIn("Download Relay 1.0.0 (ad hoc)", page)
            self.assertIn("Gatekeeper may block", page)
        self.assertIn(appcast.AD_HOC_NOTICE, appcast.notes("v1.0.0", "ad-hoc"))
        self.assertNotIn(appcast.AD_HOC_NOTICE, appcast.notes("v1.0.0", "developer-id"))

    def test_initial_metadata(self):
        info = appcast.INFO
        self.assertEqual(info["SUFeedURL"], appcast.SITE + "appcast.xml")
        self.assertTrue(info["SURequireSignedFeed"])
        self.assertTrue(info["SUVerifyUpdateBeforeExtraction"])
        self.assertFalse(info["SUEnableSystemProfiling"])
        self.assertGreater(int(info["CFBundleVersion"]), 0)
