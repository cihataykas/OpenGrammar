# The model

OpenGrammar needs a model that corrects Turkish and English without changing what is already right, answers in well under a second, and leaves memory for other apps.

Measured on an M1 Pro with 32 GB through the app's own prompts and engine (`opengrammar-eval`). A correction counts only if it matches an accepted answer exactly.

`Evals/cases.json`, 30 sentences used while writing the prompts:

| Model (4 bits) | Right | Correct sentences changed | Median time | Tokens/s |
|---|---|---|---|---|
| **Gemma 4 E4B** | **28 / 30** | **0 / 8** | **0.5 s** | **43** |
| Gemma 4 E4B QAT | 25 / 30 | 2 / 8 | – | 28–30 |
| Qwen3.5 4B | 20 / 30 | 2 / 8 | 0.7 s | 35 |
| Gemma 4 12B | 12 / 30 ¹ | 4 / 8 | 1.9 s | 17 |

¹ Not a fair score: many answers were lost to a thinking mode the prompt did not switch off. It was ruled out for its speed.

`Evals/heldout.json`, 30 sentences the prompts were not written for: Gemma 4 E4B got 28 right, the QAT version 29. Over both sets the plain version is ahead (56 against 54), faster and smaller.

Since then two failures of that set became rules in the code and three sentences were added to it, so it is no longer unseen. It now stands at 33 of 33, and `cases.json` at 28 of 30, with 0 of 16 correct sentences changed.

"0 correct sentences changed" weighs the most. A missed mistake is a pity, a wrong underline makes people turn the feature off.

## Known weak spots

- Turkish idioms are sometimes taken literally.
- "o da" and "oda" are confused in some sentences.
- Synonyms for rare Turkish words can be wrong.
- Some inflected forms in translations into Turkish are wrong ("çeyrin" for "çeyreğin").

Rules without exceptions that the model does not follow reliably, such as "İngilizceye" without an apostrophe, are in `TurkishRules.swift`.
