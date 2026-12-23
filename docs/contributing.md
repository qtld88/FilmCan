# Contributing

Help improve FilmCan.

---

## Report Bugs

[Open an issue](https://github.com/qtld88/FilmCan/issues) with:
- macOS version
- FilmCan version
- Steps to reproduce
- Expected vs actual result

---

## Request Features

Describe your use case and why it helps.

---

## Code Contributions

**Requirements**: macOS 13+, Xcode 15 (Swift 5.9), and `brew install rsync`. FilmCan does not run rsync: the build takes `libxxhash` from it. Without it a Debug build still succeeds, but checksums cannot be computed.

```bash
git clone https://github.com/qtld88/FilmCan.git
cd FilmCan
open FilmCan/FilmCan.xcodeproj
```

**Test checklist:**
Follow the [smoke QA checklist](./smoke-qa-checklist.md) before submitting a release or major change.

---

## Questions

Open a discussion or issue on GitHub.
