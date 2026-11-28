#!/bin/zsh
# GitHub git clones of the binary-heavy dependencies (FFmpegBuild 380 MB, LibDovi)
# crawl at ~90 KB/s from here, while codeload tarballs run at MB/s. This keeps local
# tagged git mirrors and points SwiftPM (CLI and Xcode) at them.
#
# The tracked Package.resolved files pin the mirrors' own commits, which a tarball can't
# recreate, so the mirrors live outside ~/Library/Caches (macOS purges it) and a missing
# one is first restored from a SwiftPM cache that still holds the pinned commit.
#
# Usage: Scripts/spm-mirrors.sh [checkout]   (default: this checkout)
# Re-run after bumping a dependency version in MezzanineKit/Package.swift.
set -euo pipefail
here=${0:A:h:h}
root=${${1:-$here}:A}
M=${MEZZANINE_SPM_MIRRORS:-$HOME/.mezzanine/spm-mirrors}
mkdir -p $M
typeset -A deps=(
  AetherEngine "superuser404notfound/AetherEngine 7.67.0"
  FFmpegBuild "superuser404notfound/FFmpegBuild 3.15.0"
  LibDovi "superuser404notfound/LibDovi 2.2.0"
  LibTrueHD "superuser404notfound/LibTrueHD 3.2.0"
  GRDB.swift "groue/GRDB.swift v7.12.0"
  SMBClient "kishikawakatsumi/SMBClient 0.3.1"
)

# The commit Package.resolved pins for a repository; empty when it pins none.
pinned() {
  /usr/bin/python3 -I -c '
import json, sys
for pin in json.load(open(sys.argv[1]))["pins"]:
    if pin["location"].lower().removesuffix(".git").endswith("/" + sys.argv[2].lower()):
        print(pin["state"]["revision"])
' "$root/MezzanineKit/Package.resolved" "$1"
}

has_tag() { git -C "$1" rev-parse -q --verify "refs/tags/$2" >/dev/null 2>&1 }
has_commit() { [[ -z $2 ]] || git -C "$1" cat-file -e "$2^{commit}" 2>/dev/null }

# A SwiftPM cache holding both the tag and the pinned commit; empty when there is none.
cached() {
  local cache
  for cache in "$here"/MezzanineKit/.build/repositories/$1-*(N/) \
               "$here"/build.noindex/DerivedData/SourcePackages/repositories/$1-*(N/) \
               "$HOME/Library/Caches/mezzanine-spm-mirrors/$1"(N/); do
    if has_tag $cache $2 && has_commit $cache "$3"; then print -r -- $cache; return; fi
  done
}

for name spec in ${(kv)deps}; do
  repo=${spec%% *}; tag=${spec##* }
  want=$(pinned $repo)
  from=$(cached $name $tag "$want")
  if has_tag "$M/$name" $tag && { has_commit "$M/$name" "$want" || [[ -z $from ]] }; then
    : # good as it is (or nothing better is at hand, as during a version bump)
  elif [[ -n $from ]]; then
    rm -rf "$M/$name"
    git clone -q --bare --no-hardlinks "$from" "$M/$name"
  elif [[ -z $want ]]; then
    echo "$name skipped (Package.resolved doesn't use it)"
    continue
  else
    rm -rf "$M/$name"; mkdir -p "$M/$name"
    curl -fsSL "https://codeload.github.com/$repo/tar.gz/refs/tags/$tag" | tar xz -C "$M/$name" --strip-components=1
    (cd "$M/$name" && git init -q && git add -A && git -c user.name=mirror -c user.email=mirror@local commit -q -m "mirror $repo $tag" && git tag "$tag")
    has_commit "$M/$name" "$want" ||
      print -u2 "warning: $name rebuilt from a tarball; Package.resolved pins $want, which it doesn't hold"
  fi
  (cd "$root/MezzanineKit" && swift package config set-mirror --original "https://github.com/$repo" --mirror "file://$M/$name")
  echo "$name $tag"
done
# Xcode reads its own copy of the mirror configuration.
D="$root/Mezzanine.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/configuration"
mkdir -p "$D" && cp -f "$root/MezzanineKit/.swiftpm/configuration/mirrors.json" "$D/"
