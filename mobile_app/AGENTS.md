# Repository Guidelines

## Project Structure

AgrifyConnect is a Flutter marketplace app. Run commands from `mobile_app/`.
`lib/main.dart` wires up routes and providers. Role-specific screens live in
`lib/screens/{customer,rider,vendor}/`, with shared screens in `lib/screens/common/`
and reusable UI in `lib/widgets/`. Keep state in `lib/provider/`, API calls in
`lib/services/`, and endpoint definitions in `lib/utils/api_endpoints.dart`.
Models live in `lib/models/`. Register new bundled assets in `pubspec.yaml`
when they fall outside the existing `assets/icons/` and `assets/images/` entries.

## Build, Test, and Development

- `flutter pub get` installs dependencies. Use the SDK pinned in `.fvmrc`, or
  prefix Flutter commands with `fvm` if you manage SDKs that way.
- `flutter run` launches the app on a connected device or emulator. Run
  `flutter devices` to list targets and `flutter build apk --debug` to build a
  local Android APK.
- `flutter analyze` runs the analyzer with `flutter_lints`. Use
  `dart format <changed-paths>` before submitting.

Copy `.env.example` to `.env` and fill in the settings needed for your work.
`lib/utils/url.dart` currently selects `STAGING_URL`. Flutter bundles `.env`,
so keep server secrets out of it and leave local credentials uncommitted.

## Coding Style and Testing

Use two-space Dart indentation, `UpperCamelCase` types, `lowerCamelCase`
members, and `snake_case.dart` for new files. Preserve established filenames
when editing legacy screens. Regenerate Hive adapters with
`dart run build_runner build` when changing annotated models.

Use `flutter_test` and `test/<feature>_test.dart`. Mock HTTP and preferences
so tests can run without a live backend. Cover the changed behavior and its
relevant failure states. Run `flutter test test/marketplace_search_test.dart`
for a focused example or `flutter test` for all locally available tests. Check
the ignore rules when adding a test because some test files are local only.

## Commits and Pull Requests

Recent commits use short, plain-language summaries. Name the feature and the
change, for example, `Refresh rider incoming orders on live updates`. In the PR,
describe the behavior change, list verification commands and results, link the
related issue when available, and attach screenshots or recordings for UI changes.
