#!/usr/bin/env bash
#
# release.sh: cut a Loop release. Bumps the version, commits, tags vX.Y.Z and
# pushes. The Release workflow (.github/workflows/release.yml) then archives
# the tagged commit, signs it for the App Store and uploads it to TestFlight.
# Nothing is built on this Mac.
#
# Usage, from the repository root, on main at origin/main with a clean tree:
#   bash Scripts/release.sh --minor     # 0.1.0 -> 0.2.0: new features
#   bash Scripts/release.sh --patch     # 0.1.0 -> 0.1.1: fixes and small adjustments
#   bash Scripts/release.sh --major     # 0.9.0 -> 1.0.0
#   bash Scripts/release.sh 0.4.0       # an explicit version
#
# It asks before it changes anything. Without a terminal, pipe the answer:
#   echo y | bash Scripts/release.sh --minor
#
# The build number goes up by one with every release, across versions, so
# App Store Connect never sees the same one twice.
set -euo pipefail

REPO="aftrnd/loop"            # origin, lowercased for comparison
PROJECT="Loop.xcodeproj"
PBXPROJ="${PROJECT}/project.pbxproj"

die()  { printf '\n  error: %s\n' "$*" >&2; exit 1; }
info() { printf '  %s\n' "$*"; }

# ---------- preflight ----------

[ -f "${PBXPROJ}" ] || die "Run this from the repository root: bash Scripts/release.sh"

git diff --quiet          || die "Uncommitted changes. Commit or stash them first."
git diff --staged --quiet || die "Staged changes. Commit them first."

ORIGIN_URL="$(git remote get-url origin 2>/dev/null)" || die "No origin remote."
ORIGIN_SLUG="$(printf '%s' "${ORIGIN_URL}" \
    | sed -E -e 's#^(https://|ssh://)?([^@/]+@)?github\.com[:/]##' -e 's#/$##' -e 's#\.git$##' \
    | tr '[:upper:]' '[:lower:]')"
[ "${ORIGIN_SLUG}" = "${REPO}" ] || die "origin is ${ORIGIN_URL}, not github.com/${REPO}."

# The tag must land on main as GitHub has it, so the push moves main and
# nothing else.
[ "$(git symbolic-ref -q --short HEAD)" = main ] || die "Check out main first."
git fetch -q origin main || die "Couldn't fetch origin/main."
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] \
    || die "main isn't at origin/main. Pull or push so they match, then run this again."

bash "$(dirname "${BASH_SOURCE[0]}")/check-version.sh" >/dev/null

# ---------- the new version ----------

CURRENT_VERSION="$(grep -oE 'MARKETING_VERSION = [^;]+' "${PBXPROJ}" | awk '{print $3}' | head -1)"
CURRENT_BUILD="$(grep -oE 'CURRENT_PROJECT_VERSION = [^;]+' "${PBXPROJ}" | awk '{print $3}' | head -1)"

IFS='.' read -r MAJOR MINOR PATCH <<< "${CURRENT_VERSION}"
ARG="${1:-}"
case "${ARG}" in
    --major) NEW_VERSION="$((MAJOR + 1)).0.0" ;;
    --minor) NEW_VERSION="${MAJOR}.$((MINOR + 1)).0" ;;
    --patch) NEW_VERSION="${MAJOR}.${MINOR}.$((PATCH + 1))" ;;
    "")      die "Say which kind of release: --minor (features), --patch (fixes), --major, or a version like 0.4.0." ;;
    *)       NEW_VERSION="${ARG#v}" ;;
esac
[[ "${NEW_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Version '${NEW_VERSION}' must be three numbers (X.Y.Z)."

# Versions only go up: App Store Connect refuses a version below one it has seen.
newest="$(printf '%s\n%s\n' "${CURRENT_VERSION}" "${NEW_VERSION}" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
[ "${NEW_VERSION}" != "${CURRENT_VERSION}" ] && [ "${newest}" = "${NEW_VERSION}" ] \
    || die "${NEW_VERSION} is not above the current ${CURRENT_VERSION}."

NEW_BUILD="$((CURRENT_BUILD + 1))"
TAG="v${NEW_VERSION}"
git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null && die "Tag ${TAG} already exists."
git ls-remote --exit-code --tags origin "refs/tags/${TAG}" >/dev/null 2>&1 && die "Tag ${TAG} already exists on origin."

echo ""
info "Current: ${CURRENT_VERSION} (build ${CURRENT_BUILD})"
info "New:     ${NEW_VERSION} (build ${NEW_BUILD})"
info "Tag:     ${TAG}, pushed to ${ORIGIN_URL}"
info "Then:    the Release workflow uploads build ${NEW_BUILD} to TestFlight"
echo ""
read -rp "  Bump to ${NEW_VERSION}, tag ${TAG} and push? [y/N] " CONFIRM || CONFIRM=""
[[ "${CONFIRM}" =~ ^[Yy]$ ]] || { echo "  Nothing changed."; exit 0; }

# ---------- bump, commit, tag, push ----------

# Both build configurations, in place. Not agvtool: it writes literals into
# Info.plist files instead of the build settings.
sed -i '' -E \
    -e "s/(MARKETING_VERSION = )[^;]+;/\1${NEW_VERSION};/" \
    -e "s/(CURRENT_PROJECT_VERSION = )[^;]+;/\1${NEW_BUILD};/" \
    "${PBXPROJ}"
bash "$(dirname "${BASH_SOURCE[0]}")/check-version.sh" "${TAG}"

git add "${PBXPROJ}"
git commit -q -F - <<MSG
chore: release ${NEW_VERSION} (build ${NEW_BUILD})

STABLE: Version bump only; the same code as the commit before it.
MSG
git tag -a "${TAG}" -m "Loop ${NEW_VERSION}"
git push -q --atomic origin main "${TAG}"

echo ""
info "Pushed main and ${TAG}."
info "Follow the upload: gh run list --workflow release.yml --repo ${REPO}"
