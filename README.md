<p align="center">
  <img src=".github/assets/icon.webp" width="160" alt="Searoom icon">
</p>

<h1 align="center">Searoom</h1>

<p align="center">
  A macOS menu bar app that shows what fills your disk,<br>what is safe to delete, and why.
</p>

<p align="center">
  <a href="https://github.com/hteppl/searoom/releases/latest"><img src="https://img.shields.io/github/v/release/hteppl/searoom?label=version&color=0068d9" alt="Latest release"></a>
  <a href="https://github.com/hteppl/searoom/actions/workflows/release.yml"><img src="https://img.shields.io/github/actions/workflow/status/hteppl/searoom/release.yml?label=build&event=push" alt="Build status"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-1d1d1f?logo=apple&logoColor=white" alt="macOS 13 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon%20%7C%20Intel-1d1d1f" alt="Apple silicon and Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-1b7a37" alt="MIT license"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6-f05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0068d9" alt="SwiftUI and AppKit">
  <img src="https://img.shields.io/badge/dependencies-none-1b7a37" alt="No dependencies">
  <img src="https://img.shields.io/badge/usage%20data-none%20sent-1b7a37" alt="Sends no usage data">
</p>

<p align="center">
  <a href="https://github.com/hteppl/searoom/releases/latest"><b>Download</b></a> ·
  <a href="#what-it-checks">What it checks</a> ·
  <a href="#safety-rules">Safety rules</a> ·
  <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <img src=".github/assets/window.webp" width="49%" alt="Main window: disk usage and caches that are safe to delete">
  <img src=".github/assets/evidence.webp" width="49%" alt="An old project with the reasons for and against deleting it">
  <img src=".github/assets/panel.webp" width="49%" alt="Panel in the menu bar">
  <img src=".github/assets/confirm.webp" width="49%" alt="Confirmation that lists everything that will be deleted">
</p>

<p align="center"><sub>The screenshots show example data.</sub></p>

Cleaning tools usually stop at caches. Searoom also looks at the context: is this old project fully on GitHub, did a coding agent leave a forgotten worktree here, was this Docker image downloaded, or built on this Mac and stored nowhere else.

## What it does

- Shows free space in the menu bar, with a panel behind it: disk usage and the largest things you can remove.
- Stays in the menu bar when you close the window, also with ⌘Q. To stop it, press **Quit** in the panel or ⌥⌘Q.
- Checks the disk once a day at 12:00 at the lowest system priority. In Settings you can choose every 2, 4, 6 or 12 hours, every day, every week or only by hand, and see how long the last checks took and what your choice costs. If the Mac was asleep, the check runs after it wakes up.
- Checks as much as you want: a light check looks only at Docker and caches, a full one at everything, and in Settings you can switch single parts on and off, for example git repositories. Folders you exclude there are never offered or deleted, also not as part of a larger folder.
- Sorts everything into three groups:
  - **Safe to delete**: comes back by itself or has a verified copy.
  - **Your call**: may be the only copy, so you decide.
  - **Leave alone**: listed with the reason, and cannot be deleted from the app.
- Lets you open every item and see the files that would go and what next to them stays.

## What it checks

| Area | Details |
|---|---|
| Git repositories | Idle for 60 days or more. Safe only without uncommitted changes, stashes, hidden edits, unpushed branches or tags, and files outside git such as `.env`. Commits are compared with the server through `git ls-remote`, not with local refs. |
| Coding agents | Idle worktrees, including `.claude/worktrees`, and old Claude Code sessions. Sessions of Claude Code and Codex also tell when a project was last worked on. |
| Dependencies | `node_modules`, `.venv`, `target` and similar folders in idle projects, when the manifest that restores them is present. |
| Docker | Build cache, untagged images, downloaded and locally built images, stopped containers, volumes. |
| Caches | npm, pnpm, Yarn, Bun, pip, uv, Go, Cargo, Gradle, Homebrew, Xcode, JetBrains, Chrome, Electron apps and more. |
| Whole disk | The summary covers macOS and its hidden volumes, apps, your home folder and shared folders. What macOS does not let the app read is shown as **Not checked**. |
| Everything else | Large old files, old installers, folders without git, apps you have not opened for half a year. |

## Safety rules

- Nothing is deleted without your confirmation, and the confirmation lists what will go.
- Projects, worktrees and dependencies are checked again right before deletion. If something changed, they are left alone.
- Projects and personal files go to the Trash. Caches, dependencies, worktrees and Docker data are deleted for good.
- Items that may be the only copy are never preselected. If they do not go to the Trash, you confirm them separately.
- Named Docker volumes and repositories with work that exists only on this Mac cannot be deleted from the app.
- An app's cache is locked while that app is running. JetBrains Local History is never touched.
- Two independent locks. A check decides what to offer, and right before deletion a separate list of allowed places decides again. Anything not on that list is refused: macOS, `/Library`, `/Applications`, passwords, settings, mail, app data.
- Paths outside your home folder, on another disk, or behind a symlink are refused. So are files inside photo libraries, apps and other packages.
- The app never deletes with administrator rights, never forces a Docker removal, and leaves Docker alone when it is connected to another computer.

Searoom sends no usage data. During a check it contacts only the servers of your own repositories through `git ls-remote` and, if the GitHub CLI is installed, compares commits through `gh`.

## Install

Requires macOS 13 or later. Releases have two DMGs: `arm64` for Apple silicon and `x86_64` for Intel.

1. Open the DMG and drag Searoom to Applications.
2. The build is not notarized by Apple, so macOS blocks the first launch. Open System Settings, then Privacy & Security, and click **Open Anyway**.
3. Turn on **Start at login** in the Searoom settings.

Searoom works without extra permissions. To let it also check Desktop, Documents, Downloads and the Trash, add it to **Full Disk Access** in Privacy & Security and restart it. Access to single folders is not enough.

If the switch is on but Searoom still reports no access, the permission belongs to an older build: without a developer certificate macOS treats every build as a different app. Remove Searoom from the list with the minus button and add it again.

## Built with

| | |
|---|---|
| Language | Swift 6 with strict concurrency checks |
| Interface | SwiftUI in an AppKit shell, light and dark |
| Build | Swift Package Manager, no Xcode project |
| Tests | Swift Testing |
| Releases | GitHub Actions builds a DMG for Apple silicon and for Intel |
| Size | About 1 MB to download |

## Build from source

You need the Xcode command line tools (`xcode-select --install`). There are no other dependencies.

```bash
./packaging/build.sh                          # dist/Searoom.app and a DMG
.build/release/Searoom --scan --report        # check the disk and print the result
./packaging/test.sh                           # tests use temporary folders only
```

Run `./packaging/local-cert.sh` once before building if you want macOS to keep the permissions of the app between builds. It creates a signing certificate in your login keychain.

To sign a build with an Apple Developer ID, set `SIGN_IDENTITY` before running `build.sh`.

## Publish a release

1. Change `AppInfo.version` in `Sources/Searoom/Core/Model/Config.swift` and commit it.
2. Push a tag with the same number:

```bash
git tag v0.2.0 && git push origin v0.2.0
```

GitHub runs the tests, builds both DMGs and publishes them as a release (`.github/workflows/release.yml`). If the tag and the version differ or a test fails, nothing is published.

## Where things live

Settings, the last result, the cost of the last 10 checks (`checks.json`) and the deletion history (`history.jsonl`, at most 200 KB) are in `~/Library/Application Support/Searoom`. The cost is measured on your Mac and stays there.

| Path in `Sources/Searoom` | Purpose |
|---|---|
| `Core/Scan` | Finding things. `Scan.swift` runs the parts in order, `Tree` and `Walk` measure folders, `GitCheck` decides whether a repository can go, and every other area has a file of its own |
| `Core/Deletion` | Deleting them. `Actions` checks everything again and deletes, `DeletionRules` is the list of allowed places |
| `Core/Model` | What is saved: settings, results, the schedule, all texts |
| `Core/System` | Files, processes and command line tools |
| `UI` | Menu bar item, panel and window |

To support another cache, add a line to `known` in `Caches+Known.swift`. To check something new, add a case to `Part`; the compiler then shows most places that need it, and `Scan.run` has to call the new check.

The code is formatted with the formatter that comes with Swift, with the rules in `.swift-format`:

```bash
swift format -i -r Sources Tests packaging Package.swift
```

## License

MIT
