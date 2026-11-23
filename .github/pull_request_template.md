## Summary

<!-- One or two sentences: what changed, and why. Link the issue if there is one, for example Fixes #12. -->

## Scope

<!-- Which parts of Leaf this touches. Delete the lines that do not apply. -->

- Area: Clean / Software / Optimize / Disk / Status / Menu bar / Settings / Other
- User-visible: yes / no
- Needs a new permission or a System Settings page: yes / no

## What a user sees

<!-- Before and after, in plain language. For a bug fix, describe the old failure and the new result. -->

## How to verify

macOS version:

Mac: Apple silicon / Intel

- [ ] `swift test`
- [ ] `swift build`
- [ ] Packaged app, if the change depends on signing, the menu bar, or login items: `./scripts/package-app.sh`

Manual steps:

1.
2.
3.

<!-- Name the pages you opened. For cleanup, uninstall, or disk tidy, say whether the files landed in the Trash and whether a confirmation appeared first. -->

## Interface copy

<!-- Delete this section if no user-visible string changed. -->

- [ ] New strings are keyed from Simplified Chinese in `Sources/Leaf/Localization.swift`
- [ ] English and Traditional Chinese translations are included
- [ ] German, French, Japanese, and Korean translations are included, or the phrase falls back to English on purpose
- [ ] Format tokens such as `%@`, `%d`, and `%.0f` keep the same kinds and order in every translation

## Safety

- [ ] Cleanup, uninstall, and disk tidy still move files to the Trash and ask before doing so
- [ ] The change does not permanently delete files or force-quit the user's apps
- [ ] No secrets, `.build/`, `dist/`, third-party installers, or decompilation output are included

## License

- [ ] These changes can be offered under the [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0)
- [ ] `Required Notice: Copyright Hisn00w` stays in `LICENSE`
