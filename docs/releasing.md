# Releasing

Every merge into `main` that users will notice becomes a new version. The [Release workflow](../.github/workflows/release.yml) tests and builds the app, has it notarized by Apple, and publishes a release with `OpenGrammar.dmg`. Nothing has to be done by hand.

The title of the pull request decides the version. Merge with "Squash and merge", so that the title becomes the commit.

| Title | Version |
|---|---|
| `feat: …` | 0.1.0 → 0.2.0 |
| `fix: …`, `perf: …` | 0.1.0 → 0.1.1 |
| `feat!: …` (something works differently now) | 1.2.0 → 2.0.0, and before 1.0 the same as `feat` |
| `docs`, `test`, `ci`, `chore` and the like, and everything for the website, such as `feat(site): …` | no release |

The notes list the merged pull requests. They can be edited on GitHub afterwards.

The download button in the README points to `releases/latest/download/OpenGrammar.dmg`, which GitHub forwards to the newest release. It works once the repository is public.

## The website

[opengrammar.cihataykas.com](https://opengrammar.cihataykas.com) is the Cloudflare Worker `opengrammar-web`, which only serves files ([`wrangler.jsonc`](../wrangler.jsonc)). It serves the disk image of the newest release itself. Start the [Website workflow](../.github/workflows/pages.yml) by hand after a change in `site/` and after a release. It needs the repository secrets `CLOUDFLARE_API_TOKEN` (Cloudflare's template "Edit Cloudflare Workers") and `CLOUDFLARE_ACCOUNT_ID`.

By hand: `scripts/build-site.sh && wrangler deploy`.

## If a release fails


Run the workflow again. Started by hand on `main`, it does the same as a merge. Started on another branch, it only builds the disk image and attaches it to the run.

## Once: the signing secrets

The workflow needs an [Apple Developer](https://developer.apple.com/programs/) membership and these repository secrets (Settings → Secrets and variables → Actions):

| Secret | What it is |
|---|---|
| `DEVELOPER_ID_CERTIFICATE` | A "Developer ID Application" certificate with its private key, exported from Keychain Access as `.p12`, in base64: `base64 -i certificate.p12 \| pbcopy` |
| `DEVELOPER_ID_PASSWORD` | The password chosen for that export |
| `NOTARY_KEY` | The content of an App Store Connect API key (`.p8`, Users and Access → Integrations, role Developer) |
| `NOTARY_KEY_ID` | Its key ID |
| `NOTARY_ISSUER_ID` | The issuer ID shown above the list of keys |

The certificate can be made in Xcode → Settings → Accounts → Manage Certificates → + → Developer ID Application. Only the account holder can do this.

## By hand

```bash
scripts/build-app.sh && scripts/make-dmg.sh
```

Without a Developer ID certificate, the image works on the Mac that built it. Other Macs warn that the app cannot be checked.
