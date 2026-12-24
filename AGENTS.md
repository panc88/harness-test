# Rules for agents in this repository

This is a throwaway repository for testing the new development workflow
(`panc88/dev-blueprint`). It holds a toy app only.

- Never add real data. Use `app/fake_data.py` for anything that needs data.
- Files under `.github/workflows/` are the operator's. Change one only when he asked for that
  change, and say so at the top of the pull request; he decides and merges it.
- Work on a branch and open a pull request; never push to `main`.
- Open pull requests as drafts. Mark them ready only when the `checks` workflow passes;
  that starts Codex's review.
- When Codex leaves findings: fix them, push, then comment `@codex review` on the pull
  request so Codex looks at the new commit. At most two rounds; then add the label
  `needs-panco` and stop.
- Never put secrets, tokens or addresses in any file.

## Review guidelines

- In `app/stats.py`, every function takes the list it works on as a parameter named `values`.
  A function that names this parameter differently is a P1 finding.
