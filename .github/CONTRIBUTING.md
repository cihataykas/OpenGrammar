# Contributing

Bug reports, wrong corrections and pull requests are welcome. For anything larger than a fix, open an issue first, so nobody works in vain.

## Reporting a wrong correction

This is the most useful report there is. Use the "Wrong correction" form with the exact sentence, what the app made of it and what would be right. Do not paste private text; a made-up sentence with the same mistake is just as good.

## Building

See [Build](../README.md#build). Xcode with the Metal toolchain is all you need.

A signing certificate keeps the Accessibility permission across builds. A free one from Xcode → Settings → Accounts is enough.

## Before you open a pull request

```bash
cd Core && swift test
```

```bash
scripts/check-strings.py
```

- **Logic without interface or model** belongs in `Core`, with a test.
- **Changes to prompts, or to what is done with an answer**, need a run of the evaluation before and after ([how](../README.md#checks)). Put both results in the pull request. "0 clean texts changed" must stay 0: a wrong underline is worse than a missed mistake.
- **New text in the interface** needs a Turkish translation in `Resources/tr.lproj`. If you do not speak Turkish, say so in the pull request.
- **Changes to the interface** need a picture in light and dark mode. The debug build takes them all, see [Checks](../README.md#checks).
- **Reading or replacing text in other apps** has to be tried in at least one native app and one browser.

Titles of commits and pull requests follow [Conventional Commits](https://www.conventionalcommits.org): `fix: keep the selection after a failed paste`. The title of a pull request decides the [next version](../docs/releasing.md) and appears in its notes, so write it for the people who use the app.

By contributing you agree that your work is published under the [license of this project](../LICENSE): free to use, change and share, but not to sell. You keep the rights to your work, and you also allow the owner of the project, Mustafa Cihat Aykaş, to publish it under other licenses, including commercial ones.
