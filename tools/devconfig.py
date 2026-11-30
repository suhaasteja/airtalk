"""Device and bundle settings shared by the Mac-to-iPhone test tools.

DEVICE: your iPhone's identifier (`xcrun devicectl list devices`).
BUNDLE_ID_PREFIX: read from the environment, else Signing.local.xcconfig, else Signing.xcconfig.
"""
import os, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def device() -> str:
    return os.environ.get("DEVICE") or sys.exit("Set DEVICE to your iPhone's identifier (xcrun devicectl list devices)")


def bundle_prefix() -> str:
    if os.environ.get("BUNDLE_ID_PREFIX"):
        return os.environ["BUNDLE_ID_PREFIX"]
    for name in ("Signing.local.xcconfig", "Signing.xcconfig"):
        path = ROOT / name
        if path.exists():
            values = re.findall(r"^\s*BUNDLE_ID_PREFIX\s*=\s*(\S+)", path.read_text(), re.M)
            if values:
                return values[-1]
    return "com.example.airtalk"


if __name__ == "__main__":
    print(bundle_prefix())
