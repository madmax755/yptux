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
before tagging. Bump `pubspec.yaml`, `manifest.json` and the version in the
README's download links together.

## Omarchy marketplace

Not submitted yet: the owner wants to try the app against a real YPT account
first. Submitting needs their approval of the exact issue text.

## Rules

`docs/ARCHITECTURE.md` is binding. Screenshots use invented data only.
