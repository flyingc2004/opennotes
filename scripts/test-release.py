#!/usr/bin/env python3
"""Exercise the CI signing path with an in-memory throwaway key and a copy of the app."""
import os
import plistlib
import shutil
import subprocess
import tempfile
from pathlib import Path

os.chdir(Path(__file__).resolve().parents[1])
app = Path("build/便签中文版.app")
with tempfile.TemporaryDirectory() as temp:
    base = Path(temp)
    subprocess.run(["ditto", app, base / app], check=True)
    (base / "Resources").mkdir()
    shutil.copytree("scripts", base / "scripts")
    (base / ".sparkle").symlink_to(Path(".sparkle").resolve())
    code = """import Foundation
    import CryptoKit
    let key = Curve25519.Signing.PrivateKey()
    print(key.rawRepresentation.base64EncodedString())
    print(key.publicKey.rawRepresentation.base64EncodedString())"""
    sk, pk = subprocess.check_output(["swift", "-e", code], text=True).splitlines()
    info = base / app / "Contents/Info.plist"
    config = plistlib.loads(info.read_bytes())
    ver = config["CFBundleShortVersionString"]
    config["SUPublicEDKey"] = pk
    info.write_bytes(plistlib.dumps(config))
    shutil.copyfile(info, base / "Resources/Info.plist")
    subprocess.run(["codesign", "-f", "-s", "-", base / app], check=True)
    subprocess.run(["python3", "scripts/release.py", "package", ver], cwd=base, check=True,
                   env={**os.environ, "GITHUB_ACTIONS":"true", "SPARKLE_PRIVATE_KEY":sk})
    for name in ["appcast.xml", f"OpenNotes-{ver}.zip"]:
        target = base / "build/release" / name
        content = target.read_bytes()
        target.write_bytes(content[:32] + bytes([content[32] ^ 1]) + content[33:])
        proc = subprocess.run(["python3", "scripts/release.py", "verify", ver], cwd=base,
                              capture_output=True, text=True)
        if proc.returncode == 0 or "签名与应用中的公钥不匹配" not in proc.stdout:
            raise SystemExit("Unexpected verification result: " + name)
        target.write_bytes(content)
        print("Rejected modified", name)
