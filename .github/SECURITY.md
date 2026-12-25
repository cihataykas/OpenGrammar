# Security

OpenGrammar reads text in other apps, so please report anything that could expose what people write.

**Report it privately** through [Security → Report a vulnerability](https://github.com/cihataykas/OpenGrammar/security/advisories/new), not in a public issue. Say which version you use, what happens and how to repeat it. Never include real private text.

Only the latest version gets fixes.

What the app promises, and what therefore counts as a vulnerability if it fails:

- Password fields are never read.
- Text never leaves the Mac, and is never written to disk or to the log.
- The only network request is the download of the model.
- Text is only put back into the field it was read from, and the clipboard is restored.
