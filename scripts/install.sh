#!/bin/zsh
# Builds, signs and installs skarv.app for development.
#
#   SKARV_SIGNING_IDENTITY='Apple Development: ...' scripts/install.sh
#
# macOS ties skarv's permission to the certificate, so keep using the same one.
set -euo pipefail
cd "${0:a:h}/.."

app="$HOME/Applications/skarv.app"
link="$HOME/.local/bin/skarv"
identifier=dev.robinnilsson.skarv

fail() { print -u2 "error: $1"; exit 1 }

if [[ -z "${SKARV_SIGNING_IDENTITY:-}" ]]; then
    fail "set SKARV_SIGNING_IDENTITY to the name of a signing certificate. This Mac has:
$(security find-identity -v -p codesigning)"
fi
if [[ -e "$app" && "$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null)" != "$identifier" ]]; then
    fail "$app is another app, so it wasn't replaced"
fi
if [[ ( -e "$link" || -L "$link" ) && "$(readlink "$link")" != "$app/Contents/MacOS/skarv" ]]; then
    fail "$link already exists and doesn't belong to this app"
fi

swift build -c release
built="$(swift build -c release --show-bin-path)/skarv"
version="$("$built" --version)"

new="$PWD/.build/skarv.app"
rm -rf "$new"
mkdir -p "$new/Contents/MacOS"
cp "$built" "$new/Contents/MacOS/skarv"
cp App/Info.plist "$new/Contents/Info.plist"
mkdir -p "$new/Contents/Library/LaunchAgents"
cp App/LaunchAgents/$identifier.plist "$new/Contents/Library/LaunchAgents/"
plutil -insert CFBundleShortVersionString -string "$version" "$new/Contents/Info.plist"
plutil -insert CFBundleVersion -string "$version" "$new/Contents/Info.plist"
codesign --force --sign "$SKARV_SIGNING_IDENTITY" "$new"
codesign --verify --strict "$new"

# Copied before the old app is stopped and removed, so that a failed copy leaves the old one in place.
staged="${app:h}/.skarv-new.app"
mkdir -p "${app:h}" "${link:h}"
rm -rf "$staged"
ditto "$new" "$staged"

# Finds the process by its executable file, because one started through the link has another command line.
running() { [[ -e "$app/Contents/MacOS/skarv" ]] && lsof -a -u "$UID" -d txt -t -- "$app/Contents/MacOS/skarv" }

was_running=false
if pids="$(running)"; then
    was_running=true
    kill -TERM ${(f)pids}
    for _ in {1..50}; do
        running >/dev/null || break
        sleep 0.1
    done
    running >/dev/null && fail "the running skarv didn't stop"
fi

rm -rf "$app"
mv "$staged" "$app"
ln -sfn "$app/Contents/MacOS/skarv" "$link"
print "Installed skarv $version in $app"

if $was_running; then
    # Started by macOS if `skarv service install` was used, so that it also comes back after a crash.
    launchctl kickstart "gui/$UID/$identifier" 2>/dev/null || open -g "$app"
    print "Restarted skarv"
fi
