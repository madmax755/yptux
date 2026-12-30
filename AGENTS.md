# Agent instructions

yptux is public. `main` is what people read and what `omarchy plugin add` clones,
so keep it working.

## Before pushing

```sh
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
tool/e2e.sh          # after packaging/build.sh
```

## Releases

Pushing a `v*` tag publishes a GitHub release with the packages. Ask the owner
before tagging. Releases are immutable, so a mistake needs a new version.

1. Bump `pubspec.yaml`, `manifest.json` and `appVersion` in
   `lib/ui/settings/account_groups.dart` together, push, then tag.
2. Once the release is up, update the README's install section on `main`: the
   links and the SHA-256 of each package. Until then it keeps pointing at the
   previous release.

## Omarchy marketplace

Listed or submitted as `yptux.timer`. The ID is permanent. Each listing is tied
to one commit: after changing the widget, file their "Plugin verification" issue
for the new commit, with the owner's approval.

## Rules

`docs/ARCHITECTURE.md` is binding. Screenshots use invented data only.
