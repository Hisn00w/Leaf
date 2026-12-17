# Leaf agent notes

Leaf is a native macOS 14+ maintenance app (SwiftUI). Cleanup, uninstall, and disk tidy move files to the Trash by default and ask the user to confirm first. Do not switch those actions to permanent deletion, and do not force-quit the user's apps.

## Build

```sh
swift build
swift test
./scripts/package-app.sh
```

Dependencies are managed with Swift Package Manager. The `Leaf` executable target depends on `HardwareSensors` (IOKit). The language mode is Swift 5. After interface or behavior changes, run the related tests. The package script writes `dist/Leaf.app`.

## Release checklist

- Before tagging a release, update the download badges, direct asset links, installation instructions and current version/build references in `README.md` and every `docs/README.*.md`. Include the changes in the release commit. Keep historical references accurate and label older screenshots with their actual version.
- Write Chinese and English notes in `docs/releases/vX.Y.Z.md`. After publishing, verify the GitHub Latest release, README download links and Sparkle appcast point to the same version and archive.
- Use a temporary, non-indexed location for screenshot copies of Leaf. Remove only the temporary copies you created after they exit. Do not leave extra launchable copies under `dist/guide` or move a running app.

## Language

Interface copy uses Simplified Chinese as the lookup key, resolved by `tr()` in `Sources/Leaf/Localization.swift`. Navigation and status sentences live in `L10n`. Structured German, French, Japanese, and Korean translations live in `Sources/Leaf/Localization+LanguageTables.swift`.

Supported languages are `zh-Hans`, `zh-Hant`, `en`, `de`, `fr`, `ja`, and `ko`. The default follows the system language. When adding a user-visible string, include English and Traditional Chinese. Add German, French, Japanese, and Korean when a translation is available. Format tokens (`%@`, `%d`, `%.0f`) must keep the same kinds and order as the source string.

## License

The root `LICENSE` is PolyForm Noncommercial 1.0.0. The copyright line is `Required Notice: Copyright Hisn00w`. Do not change the license or add terms that allow personal or business commercial use unless explicitly asked.

## Git commits

Follow [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/). Do not create a commit unless explicitly asked, and do not change git configuration.

```
<type>[optional scope]: <description>

[optional body]

[optional footer]
```

Types:

| Type | Use for |
| --- | --- |
| `feat` | A user-visible capability |
| `fix` | A bug fix |
| `docs` | Documentation only |
| `style` | Formatting that does not change behavior |
| `refactor` | A behavior-preserving code change |
| `perf` | A performance change |
| `test` | Tests only |
| `build` | Build scripts, packaging, or Swift Package Manager |
| `ci` | GitHub Actions or other automation |
| `chore` | Maintenance that fits none of the above |
| `revert` | Reverting an earlier commit |

The description is imperative, lowercase, and has no trailing period. Put a scope in parentheses when it names a real area, such as `feat(settings): add language picker`. A breaking change uses `!` after the type or scope, and a `BREAKING CHANGE:` footer. Reference issues in the footer, for example `Fixes #12`.

Do not commit `.build/`, `dist/`, or secrets.
