#!/usr/bin/env bash
set -euo pipefail
out="$PWD/gallery"
mkdir -p "$out"
xcodebuild -version
xcrun simctl list devices available -j > "$out/devices.json"
udid=$(node -e "let d=require('./gallery/devices.json').devices;let models=process.env.FAMILY==='iphone'?['iPhone 17 Pro','iPhone 16 Pro']:['iPad Pro 13-inch (M5)','iPad Pro 13-inch (M4)'];for(let n of models)for(let v of Object.keys(d).sort().reverse()){let x=d[v].find(u=>u.name===n&&u.isAvailable);if(x){console.error(v,n);console.log(x.udid);process.exit(0)}}throw Error('missing model')")
(
xcrun simctl bootstatus "$udid" -b
xcrun simctl spawn "$udid" defaults write NSGlobalDomain AppleLanguages -array zh-Hant-TW en
xcrun simctl spawn "$udid" defaults write NSGlobalDomain AppleLocale -string zh_TW
xcrun simctl shutdown "$udid"
xcrun simctl bootstatus "$udid" -b
xcrun simctl ui "$udid" appearance light
) &
device_boot=$!
# Only the unsigned Simulator target gets the capture hook.
swift=ios/App/App/TonecraftPlusPlugin.swift
node -e "let fs=require('fs'),p=process.argv[1],s=fs.readFileSync(p,'utf8');fs.writeFileSync(p,s.replace('bridge?.registerPluginInstance(TonecraftPlusPlugin())',v=>v+'\n#if targetEnvironment(simulator)\n        Task { @MainActor in await self.storeGallery() }\n#endif\n')+'\n'+fs.readFileSync('gallery-tools/Window.swift','utf8'))" "$swift"
xcodebuild -project ios/App/App.xcodeproj -scheme App -configuration Release -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$RUNNER_TEMP/Violin" \
  CURRENT_PROJECT_VERSION=16 MARKETING_VERSION=1.0 CODE_SIGNING_ALLOWED=NO build \
  > "$out/build.log" 2>&1 || { grep -E 'error:|failed:' "$out/build.log" | tail -n 20;exit 1; }
app="$RUNNER_TEMP/Violin/Build/Products/Release-iphonesimulator/App.app"
/usr/libexec/PlistBuddy -c 'Add :UIStatusBarHidden bool true' "$app/Info.plist"
wait "$device_boot"
xcrun simctl install "$udid" "$app"
id=com.yenhsiang.sightreadinggenerator
xcrun simctl launch "$udid" "$id" -AppleLanguages '(zh-Hant-TW)' -AppleLocale zh_TW
docs="$(xcrun simctl get_app_container "$udid" "$id" data)/Documents"
last=""
for ((i=0; i<520; i++)); do
  if [[ -f "$docs/current" ]]; then
    current=$(cat "$docs/current")
    if [[ "$current" != "$last" ]]; then
      echo "$current"
      last="$current"
      xcrun simctl io "$udid" screenshot "$out/device-$current.png" || true
    fi
  fi
  if [[ -f "$docs/failed" || -f "$docs/done" ]]; then break; fi
  sleep .25
done
cp "$docs"/*.png "$out/" || true
cp "$docs/frames.txt" "$out/" || true
if [[ -f "$docs/failed" ]]; then cat "$docs/failed";fi
if [[ ! -f "$docs/done" ]]; then xcrun simctl io "$udid" screenshot "$out/diagnostic.png";exit 1;fi
cat "$out/frames.txt"
for file in "$out"/0*.png; do
  sips -g pixelHeight -g pixelWidth -g hasAlpha "$file"
done

