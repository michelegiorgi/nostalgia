#!/bin/zsh
# Builds Nostalgia, signs it with the Developer ID and notarizes it, signs the archive with the Sparkle key in the login keychain, and publishes a GitHub release
# with the archive and appcast.xml; see docs/adr/0014-updates.md. Run outside the sandbox:
#   Scripts/release.sh 1.1.0 build/notes.md
# The second argument is the release notes, in Markdown.
set -euo pipefail

version=${1:?usage: Scripts/release.sh <version> <notes.md>}
notes=${${2:?usage: Scripts/release.sh <version> <notes.md>}:A}
[[ $version =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { echo "The version needs three numbers, as in 1.0.0." >&2; exit 1; }
[[ -s $notes ]] || { echo "No release notes in $notes." >&2; exit 1; }
# The update window shows the notes up to their Install heading, which is for a first download.
summary=$(sed '/^## Install/,$d' "$notes")
[[ -n $summary && $summary != *']]>'* ]] || { echo "The notes need text before Install, and can't contain ]]>." >&2; exit 1; }
tag="v$version"
repo=michelegiorgi/nostalgia
root=${0:A:h:h}
out="$root/build/release"
cd "$root"

[[ -z $(git status --porcelain) ]] || { echo "The working tree has changes." >&2; exit 1; }
[[ $(git branch --show-current) == main ]] || { echo "Release from main." >&2; exit 1; }
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && { echo "$tag already exists." >&2; exit 1; }

# The build number is the commit count, so each release is higher than the last.
build=$(git rev-list --count HEAD)

rm -rf "$out"
xcodebuild -project Nostalgia.xcodeproj -scheme Nostalgia -configuration Release -derivedDataPath "$out/dd" \
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" build | grep -E "error:|BUILD" || true
app="$out/dd/Build/Products/Release/Nostalgia.app"
[[ -d $app ]] || { echo "The build failed." >&2; exit 1; }

# Xcode signs the app and Sparkle.framework but leaves Sparkle's helpers ad hoc, and notarization refuses them.
# They are signed again from the inside out, then the framework and the app over them.
identity="Developer ID Application: Michele Giorgi (D4DJQLQ9ZZ)"
sparkle="$app/Contents/Frameworks/Sparkle.framework"
for part in "$sparkle"/Versions/B/XPCServices/*.xpc "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app"; do
    codesign --force --sign "$identity" --options runtime --timestamp --preserve-metadata=entitlements "$part"
done
codesign --verify --deep --strict "$app"

# Notarize with the notarytool profile in the login keychain, made once with
#   xcrun notarytool store-credentials nostalgia --apple-id <apple id> --team-id D4DJQLQ9ZZ
# then staple the ticket, so Gatekeeper opens the app offline too.
zip="Nostalgia-$version.zip"
ditto -c -k --keepParent "$app" "$out/notarize.zip"
xcrun notarytool submit "$out/notarize.zip" --keychain-profile nostalgia --wait | tee "$out/notarize.log"
grep -q "status: Accepted" "$out/notarize.log" || { echo "Notarization failed; see xcrun notarytool log <id> --keychain-profile nostalgia." >&2; exit 1; }
xcrun stapler staple "$app"
spctl --assess --type execute "$app"

# The Sparkle signature covers the final archive, with the ticket inside.
ditto -c -k --sequesterRsrc --keepParent "$app" "$out/$zip"
signature=$("$out/dd/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update" "$out/$zip")

cat > "$out/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Nostalgia</title>
    <item>
      <title>$version</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown"><![CDATA[$summary]]></description>
      <enclosure url="https://github.com/$repo/releases/download/$tag/$zip" type="application/octet-stream" $signature />
    </item>
  </channel>
</rss>
EOF

git tag "$tag"
git push origin "$tag"
gh release create "$tag" "$out/$zip" "$out/appcast.xml" --repo "$repo" --title "Nostalgia $version" --notes-file "$notes"
echo "Published $tag. Now write its version and date in index.html on the website, and deploy it."
