# Rules for agents in this repository

This is a throwaway repository for testing the new development workflow
(`panc88/dev-blueprint`). It holds a toy app only.

- Never add real data. Use `app/fake_data.py` for anything that needs data.
- Do not change files under `.github/workflows/`. Those are the operator's.
- Work on a branch and open a pull request; never push to `main`.
- Open pull requests as drafts. Mark them ready only when the `checks` workflow passes;
  that starts Codex's review.
- When Codex leaves findings: fix them, push, then comment `@codex review` on the pull
  request so Codex looks at the new commit. At most two rounds; then add the label
  `needs-panco` and stop.
- Never put secrets, tokens or addresses in any file.
