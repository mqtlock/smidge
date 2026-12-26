#!/bin/zsh
# ./build.sh          release build into build/Smidge.app
# ./build.sh debug    debug build (adds the SMIDGE_DEMO fixtures)
# ./build.sh install  release build, installed in /Applications and launched
set -euo pipefail
cd "${0:A:h}"
scripts/setup-signing.sh
# Made here, not shipped in the repo: it is based on a macOS system sound.
[[ -f scripts/Chime.wav ]] || python3 scripts/make-chime.py scripts/Chime.wav
SIGN="$HOME/Library/Application Support/Island Signing"
CONFIG=release; [[ "${1:-}" == debug ]] && CONFIG=debug
swift build -c $CONFIG
APP=build/Smidge.app
rm -rf $APP; mkdir -p $APP/Contents/{MacOS,Resources}
cp "$(swift build -c $CONFIG --show-bin-path)/Smidge" $APP/Contents/MacOS/
cp scripts/Info.plist $APP/Contents/
cp scripts/AppIcon.icns scripts/Chime.wav $APP/Contents/Resources/
security unlock-keychain -p "$(<"$SIGN/password")" "$SIGN/island.keychain-db"
codesign -f -s "Island Local Signing" --keychain "$SIGN/island.keychain-db" -o runtime \
  --entitlements scripts/entitlements.plist $APP
if [[ "${1:-}" == install ]]; then
  pkill -x Smidge && sleep 1 || true
  rm -rf /Applications/Smidge.app; ditto $APP /Applications/Smidge.app
  open /Applications/Smidge.app
fi
