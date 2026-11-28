#!/bin/zsh
# Makes a fresh git worktree buildable (swift test and xcodebuild) without downloading
# anything: writes its SwiftPM mirror configuration and clones this checkout's package
# caches into it (APFS clones: instant, no extra disk until they change).
#
# Usage: Scripts/worktree-setup.sh <worktree>
set -euo pipefail
here=${0:A:h:h}
target=${${1:?usage: Scripts/worktree-setup.sh <worktree>}:A}
[[ -f $target/MezzanineKit/Package.swift ]] || { print -u2 "not a Mezzanine checkout: $target"; exit 1 }
[[ $target != $here ]] || { print -u2 "that is this checkout"; exit 1 }

for dir in MezzanineKit/.build build.noindex/DerivedData/SourcePackages; do
  if [[ -d $here/$dir && ! -e $target/$dir ]]; then
    mkdir -p $target/${dir:h}
    /bin/cp -cR $here/$dir $target/$dir
  fi
done
$here/Scripts/spm-mirrors.sh $target
echo "ready: $target (build with -derivedDataPath build.noindex/DerivedData)"
