# Loop

Loop is a native iOS social app: a home feed of short posts ("loops") with replies, likes and photos, direct messages, and profiles. Topic accounts post the news for the topics you follow, and Discover lists them.

It is built with SwiftUI on iOS 26's Liquid Glass, with Firebase for accounts, data, media and notifications.

## Requirements

- Xcode 27, iOS 26.0 or later (iPhone and iPad)
- Xcode's Metal toolchain, for the one Metal shader: `xcodebuild -downloadComponent metaltoolchain`
- For the backend: Node 22 and the Firebase CLI (`npx firebase-tools`), with access to the `loop-84b2b` project

## Building

Open `Loop.xcodeproj` and run the Loop scheme. Swift Package Manager fetches the one dependency, `firebase-ios-sdk`. Signing uses team V5448GT345 with automatic signing.

From the command line, set `DEVELOPER_DIR` when `xcode-select` points at the Command Line Tools, and keep build output out of the repository:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild build \
  -project Loop.xcodeproj -scheme Loop -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/loop-dd
```

## Project layout

```
Loop/
  LoopApp.swift   Entry point and app delegate: Firebase, push and phone sign-in setup
  Views/          The tabs and root screens: Home, Discover, Messages, profiles, topic pages
  Features/       Authentication, Chats, Posts and Topics, each with models, view models and views
  Shared/         Reusable components (posts, cards, bubbles, the photo viewer) and services
  Models/         Users and profiles
functions/        Cloud Functions
Scripts/          Version check and release script
```

## Backend

Firebase project `loop-84b2b`: Authentication with phone numbers, Firestore, Storage, Cloud Functions and Cloud Messaging.

| Function | What it does |
|---|---|
| `postTopicStories` | Every hour, reads each topic's feeds and posts new stories as that topic's account, written by Claude |
| `sendMessageNotificationOnCreate` | Sends a push notification when a chat message is written |
| `sendNotification` | A callable that sends one push notification |

`firestore.rules` and `storage.rules` are the rules that run in production. Change them here and deploy, never in the console:

```bash
npx firebase-tools deploy --only firestore:rules,storage --project loop-84b2b --dry-run   # compile only
npx firebase-tools deploy --only firestore:rules,storage --project loop-84b2b
```

Functions, from `functions/` with Node 22 (`npm ci`; newer npm releases refuse the lock file):

```bash
npm run dry-run-topics   # fetch every feed and print the posts it would make, writing nothing
npx firebase-tools deploy --only functions:postTopicStories --project loop-84b2b
```

A deploy restarts the hourly schedule an hour later. To post sooner, force-run the `firebase-schedule-postTopicStories-us-central1` job in Cloud Scheduler.

## Development

### Branches and commits

`main` always builds. Work goes on short `<type>/<topic>` branches (`feat`, `fix`, `perf`, `refactor`, `docs`, `chore`, `test`, as in the commit prefix) and merges back with `--no-ff` once it has been run on a device, then the branch is deleted. Commits are conventional (`fix(feed): stop duplicate reply previews`), with a body that says what was broken, why, and how the change was verified. Merge commits and commits made directly on `main` end with a `STABLE:` line saying whether that commit is a safe point to go back to. Never name a branch like a version, never force-push `main`, and never move or delete a release tag. Work set aside unmerged becomes an annotated `archive/<branch>` tag.

### Versions and releases

Releases are tagged `vMAJOR.MINOR.PATCH`: minor for features, patch for fixes and small adjustments. Until 1.0 the major is 0. `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in the Xcode project are the version and build number, and only `Scripts/release.sh` changes them; `Scripts/check-version.sh` checks them on every push.

```bash
bash Scripts/release.sh --minor   # or --patch
```

On `main` at `origin/main` with a clean tree, it raises the version and the build number, commits, tags `vX.Y.Z` and pushes both. Uploading tagged builds to TestFlight is being set up.

### Secrets

No key, certificate or credential is ever committed. `.gitignore` covers the usual key files, and `functions/.gitignore` covers local environment files.

- **Claude API key** (`ANTHROPIC_API_KEY`): only in Cloud Secret Manager. To replace it, run `npx firebase-tools functions:secrets:set ANTHROPIC_API_KEY --project loop-84b2b`, paste the new key at the prompt, and deploy `postTopicStories` again so it reads the new version.
- **`Loop/GoogleService-Info.plist`**: Firebase's client configuration. Its API key identifies the project and is public by design; access is decided by the rules above and the key's restrictions in Google Cloud.
- **Signing**: certificates and profiles belong to the Apple Developer account and the Mac's keychain, never to the repository.
