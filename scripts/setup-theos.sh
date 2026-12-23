#!/bin/bash
# CI bootstrap shared by the rootless, rootful and jailed package jobs.
set -euo pipefail
: "${THEOS:?Set THEOS to the destination for the pinned Theos checkout}"
bin_dir="$HOME/.local/bin"
mkdir -p "$bin_dir"
export PATH="$bin_dir:$PATH"
if [[ -n "${GITHUB_PATH:-}" ]]; then
  echo "$bin_dir" >> "$GITHUB_PATH"
fi

# Install prebuilt ldid directly (avoids slow/broken Homebrew source builds on Intel macOS).
arch=$(uname -m)
if [[ "$arch" == "arm64" ]]; then
  ldid_asset="ldid_macosx_arm64"
else
  ldid_asset="ldid_macosx_x86_64"
fi
if ! command -v ldid >/dev/null 2>&1; then
  curl -fsSL "https://github.com/ProcursusTeam/ldid/releases/latest/download/${ldid_asset}" -o "$bin_dir/ldid"
  chmod +x "$bin_dir/ldid"
fi

# Provide a lightweight dpkg-deb wrapper using built-in macOS ar + bsdtar when dpkg-deb is absent.
if ! command -v dpkg-deb >/dev/null 2>&1; then
  cat > "$bin_dir/dpkg-deb" <<'PYEOF'
#!/usr/bin/env python3
import os, pathlib, subprocess, sys, tempfile

args = sys.argv[1:]
if not args:
    sys.exit("usage: dpkg-deb -x|-e|-f|-b ...")
mode = args[0]

def extract_member(deb, prefix, dest):
    os.makedirs(dest, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["ar", "-x", os.path.abspath(deb)], cwd=tmp, check=True)
        matches = sorted(pathlib.Path(tmp).glob(prefix + ".tar*"))
        if not matches:
            sys.exit(f"missing {prefix}.tar* in {deb}")
        subprocess.run(["tar", "-xf", str(matches[0]), "-C", dest], check=True)

if mode == "-x":
    extract_member(args[1], "data", args[2])
elif mode == "-e":
    extract_member(args[1], "control", args[2])
elif mode == "-f":
    deb = args[1]
    field = args[2] if len(args) > 2 else None
    with tempfile.TemporaryDirectory() as tmp:
        extract_member(deb, "control", tmp)
        text = (pathlib.Path(tmp) / "control").read_text(encoding="utf-8", errors="replace")
        if field is None:
            sys.stdout.write(text)
        else:
            for line in text.splitlines():
                if line.lower().startswith(field.lower() + ":"):
                    print(line.split(":", 1)[1].strip())
                    break
elif mode == "-b" or mode.startswith("-Z"):
    theos = os.environ.get("THEOS", "")
    dm = os.path.join(theos, "bin", "dm.pl")
    if os.path.isfile(dm):
        os.execvp("perl", ["perl", dm] + args)
    sys.exit("dpkg-deb -b requires THEOS/bin/dm.pl")
else:
    sys.exit(f"unsupported dpkg-deb option: {mode}")
PYEOF
  chmod +x "$bin_dir/dpkg-deb"
fi

git clone https://github.com/theos/theos.git "$THEOS"
git -C "$THEOS" checkout 5280bd038207e14f8bd76f5417aa2fe641c03228
git -C "$THEOS" submodule update --init --recursive
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
version=$(xcrun --sdk iphoneos --show-sdk-version)
mkdir -p "$THEOS/sdks"
ln -s "$sdk" "$THEOS/sdks/iPhoneOS${version}.sdk"
