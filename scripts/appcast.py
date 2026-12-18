"""Assemble a signed Sparkle feed from verified GitHub Releases."""
import argparse
import base64
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile

REPO = "matthewjrallen/relay"
SITE = "https://matthewjrallen.github.io/relay/"
CUSTOM_SITE = "https://relay.matthewallen.me/"
DOWNLOAD = f"https://github.com/{REPO}/releases/download/"
SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)
VERSION = re.compile(r"v([1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")
SIGNATURE = re.compile(rb"<!-- sparkle-signatures:\s+edSignature: ([A-Za-z0-9+/=]+)\s+length: ([0-9]+)\s+-->\s*$")
INFO = plistlib.loads(Path("Config/Info.plist").read_bytes())
ENTRY = "sparkle-item.xml"
AD_HOC_NOTICE = ("This Universal build is ad hoc signed and unnotarised. "
                 "macOS Gatekeeper may block the downloaded app. Sparkle updates use signed feeds and archives.")
CURL_HTTPS = ["curl", "--disable", "--silent", "--show-error", "--location", "--max-redirs", "5",
              "--proto", "=https", "--proto-redir", "=https"]


def sp(name):
    return f"{{{SPARKLE}}}{name}"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def version(tag):
    match = VERSION.fullmatch(tag)
    require(match is not None, f"Invalid release tag {tag}")
    return tuple(map(int, match.groups()))


def gh(*arguments, output=False):
    return subprocess.run(["gh", *arguments], check=True, text=True, capture_output=output).stdout


def releases():
    pages = json.loads(gh("api", "--paginate", "--slurp", f"repos/{REPO}/releases?per_page=100", output=True))
    return [release for page in pages for release in page]


def curl(url, file):
    subprocess.run([*CURL_HTTPS, "--fail", "--retry", "5", "--retry-all-errors", "--max-time", "120",
                    "--output", str(file), url], check=True)


def require_https_feed_route(*, allow_missing=False):
    result = subprocess.run([
        *CURL_HTTPS, "--output", "/dev/null", "--max-time", "30",
        "--write-out", "%{http_code} %{url_effective}", INFO["SUFeedURL"]
    ], check=True, capture_output=True, text=True)
    status, url = result.stdout.split(" ", 1)
    require(url == CUSTOM_SITE + "appcast.xml", f"Unexpected final appcast URL: {url}")
    require(status == "200" or (allow_missing and status == "404"), f"Appcast returned HTTP {status}")
    print(f"HTTPS appcast route returned {status} at {url}")


def verify_signature(path, signature, length):
    require(signature and len(base64.b64decode(signature, validate=True)) == 64, f"Invalid signature for {path.name}")
    require(path.stat().st_size == int(length), f"Incorrect size for {path.name}")
    subprocess.run([".build/relay-verify-signature", INFO["SUPublicEDKey"], signature, str(path)], check=True)


def verify_feed(feed):
    content = feed.read_bytes()
    footer = SIGNATURE.search(content)
    require(footer is not None, "Missing Sparkle feed signature")
    with tempfile.TemporaryDirectory() as temp:
        body = Path(temp) / "signed-feed"
        body.write_bytes(content[:footer.start()])
        verify_signature(body, footer[1].decode(), footer[2].decode())


def notes(tag, distribution):
    version(tag)
    changelog = Path("CHANGELOG.md").read_text()
    pattern = rf"^## {re.escape(tag[1:])}(?: [^\n]+)?\n(.*?)(?=^## |\Z)"
    match = re.search(pattern, changelog, re.M | re.S)
    require(match is not None and match[1].strip(), f"No changelog entry for {tag}")
    body = match[1].strip() + "\n"
    if distribution == "ad-hoc":
        body += "\n" + AD_HOC_NOTICE + "\n"
    return body


def archive_metadata(archive):
    with zipfile.ZipFile(archive) as update:
        metadata = update.getinfo("Relay.app/Contents/Info.plist")
        require(metadata.file_size < 65_536, "Unexpected bundle metadata size")
        bundled = plistlib.loads(update.read(metadata))
    require(bundled.get("RelayDistribution") in {"ad-hoc", "developer-id"}, "Invalid distribution signing mode")
    return bundled


@dataclass
class Item:
    tag: str
    build: int
    prerelease: bool
    xml: ET.Element
    distribution: str = "developer-id"

    @property
    def dmg(self):
        return f"{DOWNLOAD}{self.tag}/Relay-{self.tag[1:]}.dmg"


def verify_assets(directory, tag, prerelease, *, check_flags=True):
    version(tag)
    marketing = tag[1:]
    item = ET.parse(directory / ENTRY).getroot()
    require(item.tag == "item", "Invalid Sparkle item")
    require(item.findtext(sp("shortVersionString")) == marketing, "Marketing version does not match tag")
    build = item.findtext(sp("version"))
    require(build is not None and re.fullmatch(r"[1-9][0-9]*", build), "Invalid Sparkle build")
    initial_channel = item.findtext(sp("channel"))
    require(initial_channel in (None, "prerelease"), "Invalid Sparkle channel")
    if check_flags:
        require(not prerelease or initial_channel == "prerelease", "A stable archive cannot become a pre-release")
    else:
        require(prerelease == (initial_channel == "prerelease"), "GitHub and Sparkle channels differ")
    require(item.findtext(sp("minimumSystemVersion")) == "26.0", "Unexpected minimum macOS")
    require(item.find("description") is not None and item.find(sp("releaseNotesLink")) is None,
            "Release notes must be embedded in the signed feed")
    require(item.find(sp("deltas")) is None, "Expected a full update archive")
    enclosure = item.find("enclosure")
    zip_name, dmg_name = f"Relay-{marketing}.zip", f"Relay-{marketing}.dmg"
    require(enclosure is not None and enclosure.get("url") == f"{DOWNLOAD}{tag}/{zip_name}", "Unexpected enclosure URL")
    archive = directory / zip_name
    verify_signature(archive, enclosure.get(sp("edSignature")), enclosure.get("length"))
    bundled = archive_metadata(archive)
    require(bundled["CFBundleShortVersionString"] == marketing and bundled["CFBundleVersion"] == build,
            "Archive versions differ from the appcast")
    for key in ("CFBundleIdentifier", "SUFeedURL", "SUPublicEDKey", "LSMinimumSystemVersion",
                "SURequireSignedFeed", "SUVerifyUpdateBeforeExtraction"):
        require(bundled[key] == INFO[key], f"Unexpected archive setting {key}")
    distribution = bundled["RelayDistribution"]
    require(tag != "v1.0.0" or distribution == "ad-hoc", "Relay 1.0.0 must use ad hoc application signing")
    if distribution == "ad-hoc":
        require(AD_HOC_NOTICE in item.findtext("description", default=""),
                "The signed release notes must disclose ad hoc distribution")

    checksums = (directory / "SHA256SUMS.txt").read_text().splitlines()
    require(len(checksums) == 2, "Expected two checksums")
    expected = {dmg_name, zip_name}
    for line in checksums:
        parts = line.split()
        require(len(parts) == 2 and parts[1] in expected, "Unexpected checksum entry")
        digest, name = parts
        expected.remove(name)
        with (directory / name).open("rb") as file:
            computed = hashlib.sha256()
            for chunk in iter(lambda: file.read(1024 * 1024), b""):
                computed.update(chunk)
            require(computed.hexdigest() == digest, f"Incorrect checksum for {name}")

    if not prerelease and initial_channel:
        item.remove(item.find(sp("channel")))
    return Item(tag, int(build), prerelease, item, distribution)


def ordered(items):
    items = sorted(items, key=lambda item: version(item.tag))
    require(bool(items), "No releases")
    require(len(items) == len({item.tag for item in items}), "Duplicate release version")
    require(all(a.build < b.build for a, b in zip(items, items[1:])),
            "Sparkle builds must increase with release versions")
    require(items[0].tag == "v1.0.0" and not items[0].prerelease, "The first release must be v1.0.0 Stable")
    return list(reversed(items))


def assets_for(tag):
    return [f"Relay-{tag[1:]}.dmg", f"Relay-{tag[1:]}.zip", "SHA256SUMS.txt", ENTRY]


def collect(history, root, public=False):
    items = []
    for release in history:
        if release["draft"]:
            continue
        tag = release["tag_name"]
        version(tag)
        directory = root / tag
        directory.mkdir()
        names = assets_for(tag)
        if public:
            for name in names:
                curl(f"{DOWNLOAD}{tag}/{name}", directory / name)
        else:
            flags = [flag for name in names for flag in ("--pattern", name)]
            gh("release", "download", tag, "--repo", REPO, "--dir", str(directory), *flags)
        items.append(verify_assets(directory, tag, release["prerelease"]))
    return items


def render_website(directory, items):
    shutil.copytree("website", directory)
    stable = next((item for item in items if not item.prerelease), None)
    beta = next((item for item in items if item.prerelease and (stable is None or item.build > stable.build)), None)
    links = []
    if stable:
        signing = " (ad hoc)" if stable.distribution == "ad-hoc" else ""
        links.append(f'<a class="download" href="{stable.dmg}">Download Relay {stable.tag[1:]}{signing}</a>')
    else:
        links.append("<p>The first release is in preparation.</p>")
    if beta:
        signing = " (ad hoc)" if beta.distribution == "ad-hoc" else ""
        links.append(f'<p><a href="{beta.dmg}">Download pre-release {beta.tag[1:]}{signing}</a></p>')
    if any(item and item.distribution == "ad-hoc" for item in (stable, beta)):
        links.append("<p>Downloads marked ad hoc are unnotarised. macOS Gatekeeper may block them.</p>")
    page = directory / "index.html"
    page.write_text(page.read_text().replace("<!-- RELEASES -->", "\n      ".join(links)).replace(
        "<!-- FEED -->", '<a href="appcast.xml">Sparkle appcast</a>' if items else ""))


def write_feed(directory, items):
    feed = ET.Element("rss", version="2.0")
    channel = ET.SubElement(feed, "channel")
    ET.SubElement(channel, "title").text = "Relay"
    ET.SubElement(channel, "link").text = SITE
    ET.SubElement(channel, "description").text = "Relay software updates"
    ET.SubElement(channel, "language").text = "en"
    for item in items:
        channel.append(item.xml)
    path = directory / "appcast.xml"
    ET.indent(feed, space="  ")
    ET.ElementTree(feed).write(path, encoding="utf-8", xml_declaration=True)
    subprocess.run(["scripts/sparkle.sh", "sign_update", str(path)], check=True)
    verify_feed(path)


def create_entry(directory, tag, channel):
    expected_version, build = INFO["CFBundleShortVersionString"], INFO["CFBundleVersion"]
    require(tag == f"v{expected_version}", "Version does not match Config/Info.plist")
    with tempfile.TemporaryDirectory() as temp:
        stage = Path(temp)
        stem = f"Relay-{expected_version}"
        archive = directory / f"{stem}.zip"
        distribution = archive_metadata(archive)["RelayDistribution"]
        shutil.copyfile(archive, stage / archive.name)
        (stage / f"{stem}.md").write_text(notes(tag, distribution))
        flags = ["--channel", "prerelease"] if channel == "prerelease" else []
        subprocess.run([
            "scripts/sparkle.sh", "generate_appcast", "--maximum-deltas", "0", "--embed-release-notes",
            "--download-url-prefix", f"{DOWNLOAD}{tag}/", "--versions", build, *flags, str(stage)
        ], check=True)
        feed = stage / "appcast.xml"
        verify_feed(feed)
        found = ET.parse(feed).findall("./channel/item")
        require(len(found) == 1 and found[0].findtext(sp("version")) == build, "Incorrect generated build")
        ET.ElementTree(found[0]).write(directory / ENTRY, encoding="utf-8", xml_declaration=True)
    verify_assets(directory, tag, channel == "prerelease", check_flags=False)


def publish(args):
    tag = args.tag
    version(tag)
    history = releases()
    require_https_feed_route(allow_missing=tag == "v1.0.0" and not any(not release["draft"] for release in history))
    require(not any(release["tag_name"] == tag for release in history),
            "Release or draft already exists. Use the deploy mode for an existing release.")
    require(all(version(release["tag_name"]) < version(tag) for release in history if not release["draft"]),
            "Use a version newer than all published releases.")
    with tempfile.TemporaryDirectory() as temp:
        items = collect(history, Path(temp))
        candidate = verify_assets(args.assets, tag, args.channel == "prerelease", check_flags=False)
        items.append(candidate)
        ordered_items = ordered(items)
        render_website(args.site, ordered_items)
        write_feed(args.site, ordered_items)
        notes_file = Path(temp) / "notes.md"
        notes_file.write_text(notes(tag, candidate.distribution))
        flags = ["--prerelease"] if args.channel == "prerelease" else []
        gh("release", "create", tag, "--repo", REPO, "--verify-tag", "--draft",
           "--title", f"Relay {tag[1:]}", "--notes-file", str(notes_file), *flags,
           *(str(args.assets / name) for name in assets_for(tag)))
        gh("release", "edit", tag, "--repo", REPO, "--draft=false", "--latest=" +
           ("false" if args.channel == "prerelease" else "true"))
    verify_public(args.site, deployed=False)


def stage_site(args):
    # A redeployment may need to recover a missing feed after assets are already public.
    require_https_feed_route(allow_missing=True)
    with tempfile.TemporaryDirectory() as temp:
        items = collect(releases(), Path(temp))
        if args.promote:
            latest = ordered(items)[0]
            require(latest.tag == args.promote and latest.prerelease, "Only the latest pre-release can be promoted")
            latest.prerelease = False
            latest.xml.remove(latest.xml.find(sp("channel")))
        items = ordered(items)
        render_website(args.site, items)
        write_feed(args.site, items)
        if args.promote:
            gh("release", "edit", args.promote, "--repo", REPO, "--prerelease=false", "--latest=true")
    verify_public(args.site, deployed=False)


def verify_public(site, *, deployed):
    verify_feed(site / "appcast.xml")
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        if deployed:
            for name in ("appcast.xml", "index.html", "icon.png", "style.css"):
                hosted = root / name
                curl(SITE + name, hosted)
                require(hosted.read_bytes() == (site / name).read_bytes(), f"Unexpected hosted {name}")
        expected = ordered(collect(releases(), root, public=True))
        published = ET.parse(site / "appcast.xml").findall("./channel/item")
        # Compare structure and significant text independently of formatting whitespace.
        require([fingerprint(item.xml) for item in expected] == [fingerprint(item) for item in published],
                "Appcast items differ from public releases")
        print(f"Verified {len(expected)} signed archive(s) and their DMGs.")


def verify_live():
    require_https_feed_route()
    with tempfile.TemporaryDirectory() as temp:
        site = Path(temp)
        feed = site / "appcast.xml"
        direct = site / "direct.xml"
        curl(INFO["SUFeedURL"], feed)
        curl(CUSTOM_SITE + "appcast.xml", direct)
        require(feed.read_bytes() == direct.read_bytes(), "The two appcast routes serve different feeds")
        verify_public(site, deployed=False)


def fingerprint(element):
    return (element.tag, element.attrib, (element.text or "").strip(), tuple(map(fingerprint, element)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for action in ("prepare", "publish"):
        cmd = commands.add_parser(action)
        cmd.add_argument("tag")
        cmd.add_argument("channel", choices=["stable", "prerelease"])
        cmd.add_argument("assets", type=Path)
        if action == "publish":
            cmd.add_argument("site", type=Path)
    site = commands.add_parser("site")
    site.add_argument("site", type=Path)
    site.add_argument("--promote")
    preflight = commands.add_parser("preflight")
    preflight.add_argument("--allow-missing", action="store_true", help="Allow a 404 before the initial Pages deployment")
    commands.add_parser("verify-live")
    for action in ("verify", "preview"):
        commands.add_parser(action).add_argument("site", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "prepare":
            create_entry(args.assets, args.tag, args.channel)
        elif args.command == "publish":
            publish(args)
        elif args.command == "site":
            stage_site(args)
        elif args.command == "verify":
            require_https_feed_route()
            verify_public(args.site, deployed=True)
        elif args.command == "verify-live":
            verify_live()
        elif args.command == "preflight":
            require_https_feed_route(allow_missing=args.allow_missing)
        else:
            render_website(args.site, [])
    except (ValueError, OSError, KeyError, ET.ParseError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
