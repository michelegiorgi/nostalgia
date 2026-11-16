#!/bin/zsh
# Builds Nostalgia, signs the archive with the Sparkle key in the login keychain, and publishes a GitHub release
# with the archive and appcast.xml; see docs/adr/0014-updates.md. Run outside the sandbox:
#   Scripts/release.sh 1.1.0
set -euo pipefail

version=${1:?usage: Scripts/release.sh <version>}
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

zip="Nostalgia-$version.zip"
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
      <sparkle:releaseNotesLink>https://github.com/$repo/releases/tag/$tag</sparkle:releaseNotesLink>
      <enclosure url="https://github.com/$repo/releases/download/$tag/$zip" type="application/octet-stream" $signature />
    </item>
  </channel>
</rss>
EOF

git tag "$tag"
git push origin "$tag"
gh release create "$tag" "$out/$zip" "$out/appcast.xml" --repo "$repo" --title "Nostalgia $version" --generate-notes
