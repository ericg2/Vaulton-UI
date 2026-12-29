# `file_picker` git override (Section 5.5 blocker)

`pubspec.yaml` pins `file_picker` and all seven federated packages to commit
`39ce58c0f4c32455ff09a89e45dfaee1585d84b3` on the upstream release branch
(`https://github.com/vicajilau/flutter_file_picker.git`).

## Why the override is still required

- `desktop_drop: ^0.9.2` and `cross_file: 0.4.x` are required by the current desktop file-drop stack
  (`pubspec.lock` resolves `cross_file 0.4.0`).
- The latest published `file_picker` on pub.dev is **13.6.3**, which constrains `cross_file` to
  `^0.3.5+4` and therefore cannot coexist with `cross_file 0.4.0`.
- The `file_picker 14` / federated `cross_file 0.4` migration is merged upstream on the release branch but has
  **not been published to pub.dev** as of 2026-12-28 (`cross_file 0.4.1` is published; `file_picker 14` is not).
- Pinning every federated package (`file_picker_platform_interface`, `android_file_picker`, `file_picker_darwin`,
  `file_picker_linux`, `windows_file_picker`, `file_picker_web`, `file_picker`) to the same commit avoids mixed
  platform-interface versions at build time.

## Risk and mitigation

- Git dependencies are resolved at `flutter pub get` and require network access to GitHub during builds; the
  resolved commit is recorded in `pubspec.lock` so upgrades are explicit and repeatable.
- Review upstream security fixes before bumping the pinned ref.

## Removal criteria

Replace the git dependency and `dependency_overrides` block with a published `file_picker` release **only** when
that release declares `cross_file: ^0.4.0` (or higher) compatibility, then run:

```sh
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

and verify desktop builds (Linux/Windows/macOS) resolve a single `cross_file 0.4.x` version.
