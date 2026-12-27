<p align="center"><img src="docs/icon.png" width="128" alt=""></p>

<h1 align="center">OpenGrammar</h1>

<p align="center">
  <a href="https://github.com/cihataykas/OpenGrammar/actions/workflows/ci.yml"><img src="https://github.com/cihataykas/OpenGrammar/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-blue" alt="macOS 26 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache_2.0_%2B_Commons_Clause-orange" alt="Apache 2.0 with the Commons Clause"></a>
</p>

Correct, translate and understand text in any Mac app, with a language model that runs on your Mac. Nothing you write leaves it.

![The panel with a corrected sentence](docs/panel.png)

- **One shortcut.** Select text and press the left ⇧ twice (or your own shortcut), or click the dot that appears next to text selected with the mouse. Without a selection, the panel takes the field you are writing in, or lets you type a text or a question.
- **A dictionary under your mouse.** Hold the mouse button on a word for a moment, or press the trackpad firmly, to see what it means in that sentence, with an example and similar words. Works on selected text too.
- **It opens with an answer.** Your own text is corrected with the changes marked, foreign text is translated, a single word is explained as it is used in its sentence.
- **↩ puts the result back in place.** ⇥ goes through the tones: formal, natural, casual, shorter. It starts with the tone that fits the app (formal in Mail, casual in WhatsApp) and remembers what you really use there.
- **Ask anything** about the text: "write a polite no", "is this rude?", "shorter".
- **Underlines while you type.** Rest the mouse on a marked word to see the correction. This can be turned off everywhere or for single apps.
- **Reads text from the screen**: mark any part of an image, video or locked document.
- **A personal dictionary** of names and terms that are never changed.

Made for Turkish and English first. It also knows German, French, Spanish, Italian and a few more.

## Requirements

- A Mac with Apple silicon. The model takes about 4.5 GB of memory while the app runs, so 16 GB or more is recommended (tested with 32 GB).
- macOS 26 or later
- 5.2 GB of disk space for the model, downloaded once

## Install

[**Download OpenGrammar**](https://github.com/cihataykas/OpenGrammar/releases/latest/download/OpenGrammar.dmg), open the image and drag the app to Applications. The [releases](https://github.com/cihataykas/OpenGrammar/releases) list what is new.

On the first start the app downloads the model and needs a permission to read the selected text and put the result back. Its name depends on the version of macOS:

- **macOS 26:** Accessibility. macOS asks for it.
- **macOS 27.0 to 27.2:** Device Control and Data Access. macOS asks for it.
- **macOS 27.3 and later:** System & App Protection Override. Click **Allow…** in the app, then **+** in System Settings, choose OpenGrammar and **Override System Protections**, and confirm the warnings. With **Choose Apps**, OpenGrammar only works in the apps you choose.

Reading text from the screen also needs **Screen Recording**.

## Build

You need Xcode 27.3 or later. The Metal toolchain is a separate download:

```bash
xcodebuild -downloadComponent MetalToolchain
```

```bash
scripts/build-app.sh && open build/OpenGrammar.app
```

The script signs with the first signing certificate it finds. Without one, macOS asks for the permission again after every build.

## Privacy

- The only network request is the download of the model from Hugging Face.
- Password fields are never read. Password managers and terminals are not checked while typing.
- Text is never written to disk or to the log.
- To put text back, the app pastes it and then restores your clipboard.

## How it is built

| | |
|---|---|
| `Core` | Prompts, word-level diff, sentence splitting, dictionary and tone rules. No interface, tested in a second. |
| `Sources/OpenGrammarEngine` | Runs the model with [MLX](https://github.com/ml-explore/mlx-swift-lm) and keeps evaluated prompts, so answers start after about 0.15 s on an M1 Pro. |
| `Sources/OpenGrammar` | The app: SwiftUI with Liquid Glass, the accessibility layer, live underlines. |
| `Sources/opengrammar-eval` | Runs the cases in `Evals` through the same prompts and engine. |

The model is Gemma 4 E4B in 4 bits. [Why this one](docs/model-choice.md).

### Checks

```bash
cd Core && swift test
```

```bash
scripts/check-strings.py
```

Pictures of every screen, and a test of reading and underlining in a real text view (debug build):

```bash
CONFIGURATION=Debug scripts/build-app.sh && mkdir -p /tmp/shots && OG_PREVIEW=/tmp/shots build/OpenGrammar.app/Contents/MacOS/OpenGrammar
```

The quality of the corrections:

```bash
xcodebuild -scheme opengrammar-eval -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData -skipMacroValidation build && build/DerivedData/Build/Products/Release/opengrammar-eval Evals/heldout.json standard correct
```

## Contributing

Found a wrong correction or a bug? [Open an issue](https://github.com/cihataykas/OpenGrammar/issues/new/choose). To change something yourself, start with [CONTRIBUTING](.github/CONTRIBUTING.md). Please report security problems [privately](.github/SECURITY.md).

[What is new in every version](https://github.com/cihataykas/OpenGrammar/releases)

## License

OpenGrammar is free for everyone, at home and at work. You may use, change and share it, but you may not sell it, or a product or service that is essentially OpenGrammar. The exact terms are the [Apache License 2.0 with the Commons Clause](LICENSE).

The licenses of the packages it uses are in the app, in `ThirdPartyLicenses.txt`. The model has its own license, see [its page](https://huggingface.co/mlx-community/gemma-4-e4b-it-4bit).
