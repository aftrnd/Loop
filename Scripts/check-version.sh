#!/usr/bin/env bash
#
# check-version.sh: the version guard for Loop.
#
#   bash Scripts/check-version.sh            # 3-part version, integer build, both configurations agree
#   bash Scripts/check-version.sh v1.2.3     # also: the tag matches MARKETING_VERSION
#
# The Xcode project's build settings are the version's only source
# (MARKETING_VERSION and CURRENT_PROJECT_VERSION; the generated Info.plist
# reads them). CI runs this on every push, and the Release workflow runs it
# with the tag before it archives anything.
set -euo pipefail

PBXPROJ="$(dirname "${BASH_SOURCE[0]}")/../Loop.xcodeproj/project.pbxproj"
[ -f "${PBXPROJ}" ] || { echo "::error::${PBXPROJ} not found"; exit 1; }

fail() { echo "::error::$*" >&2; exit 1; }

versions=$(grep -oE 'MARKETING_VERSION = [^;]+' "${PBXPROJ}" | awk '{print $3}' | sort -u)
builds=$(grep -oE 'CURRENT_PROJECT_VERSION = [^;]+' "${PBXPROJ}" | awk '{print $3}' | sort -u)

[ -n "${versions}" ] || fail "No MARKETING_VERSION in ${PBXPROJ}"
[ -n "${builds}" ] || fail "No CURRENT_PROJECT_VERSION in ${PBXPROJ}"
[ "$(echo "${versions}" | wc -l | tr -d ' ')" = "1" ] || fail "MARKETING_VERSION differs between build configurations: $(echo "${versions}" | tr '\n' ' ')"
[ "$(echo "${builds}" | wc -l | tr -d ' ')" = "1" ] || fail "CURRENT_PROJECT_VERSION differs between build configurations: $(echo "${builds}" | tr '\n' ' ')"

version="${versions}"
build="${builds}"

[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "MARKETING_VERSION '${version}' must be three numbers (X.Y.Z)"
[[ "${build}" =~ ^[0-9]+$ ]] || fail "CURRENT_PROJECT_VERSION '${build}' must be an integer"

if [ -n "${1:-}" ]; then
    tag="${1}"
    [[ "${tag}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Tag '${tag}' is not a release tag (vX.Y.Z)"
    [ "${tag#v}" = "${version}" ] || fail "Tag ${tag} does not match MARKETING_VERSION ${version}. Tag releases with Scripts/release.sh, which bumps the project first."
fi

echo "version ${version} (build ${build}) OK${1:+, matches ${1}}"
