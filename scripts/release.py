#!/usr/bin/env python3
"""Package a build or independently verify a pair of Sparkle release assets."""
import hashlib
import os
import plistlib
import re
import subprocess
import shutil
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
REPO = "flyingc2004/opennotes"
BASE = "https://github.com/" + REPO + "/releases"
ACCOUNT = "flyingc2004.opennotes"
APP = "便签中文版.app"
NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", NS)
S = "{" + NS + "}"
PLIST = plistlib.loads(Path("Resources/Info.plist").read_bytes())
KEY = PLIST["SUPublicEDKey"]
SECRET = os.environ.pop("SPARKLE_PRIVATE_KEY", "")


def require(ok, error):
    if not ok:
        raise SystemExit(error)


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def version(text):
    require(re.fullmatch(r"(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)", text), "版本号无效")
    result = tuple(int(x) for x in text.split("."))
    require(result[0] <= 9712, "构建号超出范围")
    return result


def build_number(text):
    major, minor, patch = version(text)
    return f"{major + 287}.{minor}.{patch}"


def check_bundle(folder, ver):
    info = plistlib.loads((folder / "Contents/Info.plist").read_bytes())
    require(info["CFBundleShortVersionString"] == ver and info["CFBundleVersion"] == build_number(ver),
            "标签与构建版本不一致")
    require(info["CFBundleIdentifier"] == "local.stickynotescn.desktop" and info["SUPublicEDKey"] == KEY,
            "应用标识或更新公钥错误")
    require(info["SUFeedURL"] == BASE + "/latest/download/appcast.xml", "更新地址错误")
    for k in ["SURequireSignedFeed", "SUVerifyUpdateBeforeExtraction", "SURequireFeedBundleIdentifier"]:
        require(info.get(k) is True, "缺少签名校验 " + k)
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", folder)
    binary = (folder / "Contents/MacOS/StickyNotes").read_bytes()
    require(b"/Users/" not in binary and b"/private/var/folders/" not in binary, "应用内残留本机路径")
    archs = subprocess.check_output(["/usr/bin/lipo", "-archs", folder / "Contents/MacOS/StickyNotes"])
    require(set(archs.split()) == {b"x86_64", b"arm64"}, "发布版必须支持两种芯片")


def package(ver, folder):
    app = ROOT / "build" / APP
    check_bundle(app, ver)
    folder.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        path = Path(tmp).resolve()
        archive = path / f"OpenNotes-{ver}.zip"
        run("/usr/bin/ditto", "-c", "-k", "--norsrc", "--noextattr", "--keepParent", app, archive)
        notes = ROOT / "docs/releases" / (ver + ".txt")
        if notes.is_file():
            shutil.copyfile(notes, archive.with_suffix(".txt"))
        # Sparkle signs both files in one Keychain operation. The caller only
        # needs the application's public key for all verification below.
        command = [".sparkle/bin/generate_appcast", "--maximum-deltas", "0", "--embed-release-notes",
                   "--download-url-prefix", BASE + f"/download/v{ver}/", "--link", BASE]
        if SECRET:
            command += ["--ed-key-file", "-"]
        else:
            require(os.getenv("GITHUB_ACTIONS") != "true", "未配置签名密钥")
            command += ["--account", ACCOUNT]
        run(*command, path, input=SECRET.encode() if SECRET else None)
        verify(ver, path)
        archive.replace(folder / archive.name)
        (path / "appcast.xml").replace(folder / "appcast.xml")


def verify(ver, folder):
    archive = folder / f"OpenNotes-{ver}.zip"
    feed = folder / "appcast.xml"
    raw = feed.read_bytes()
    sig = re.search(rb"<!-- sparkle-signatures:\nedSignature: ([A-Za-z0-9+/=]+)\nlength: ([0-9]+)\n-->\n?\Z", raw)
    require(sig and int(sig[2]) == sig.start(), "更新清单缺少有效签名")
    def verify_bytes(path, signature, n):
        run("/usr/bin/swift", "scripts/verify-signature.swift", KEY, signature, str(n), path)
    verify_bytes(feed, sig[1].decode(), sig.start())
    channel = ET.fromstring(raw).find("channel")
    require(channel.findtext(S+"bundleIdentifier") == PLIST["CFBundleIdentifier"], "清单应用标识不匹配")
    require(len(channel.findall("item")) == 1, "只允许一个稳定版")
    item = channel.find("item")
    require(item.findtext(S+"shortVersionString") == ver and item.findtext(S+"version") == build_number(ver),
            "更新清单版本错误")
    asset = item.find("enclosure")
    require(asset.get("url") == BASE + f"/download/v{ver}/{archive.name}", "更新包链接不匹配")
    size = archive.stat().st_size
    require(asset.get("length") == str(size), "更新包大小不匹配")
    verify_bytes(archive, asset.get(S + "edSignature"), size)
    with tempfile.TemporaryDirectory() as tmp:
        run("/usr/bin/ditto", "-x", "-k", archive, tmp)
        check_bundle(Path(tmp) / APP, ver)
    print("Verified", ver, "SHA-256", hashlib.sha256(archive.read_bytes()).hexdigest())


if __name__ == "__main__":
    require(len(sys.argv) in (3, 4), "release.py package|verify VERSION [directory]")
    action, ver = sys.argv[1:3]
    version(ver)
    output = Path(sys.argv[3]) if len(sys.argv) == 4 else ROOT / "build/release"
    require(action in ("package", "verify"), "未知操作")
    if action == "package":
        package(ver, output)
    else:
        verify(ver, output)
