# Rules for every agent, in every project

## Git

- Never commit directly to the default branch (`main`, `master`, or whatever `origin/HEAD` points to).
  Create a branch first and bring the work in through a pull request.
- Never change the default branch's history: no force-push, `reset`, `rebase`, `commit --amend`,
  `filter-branch`/`filter-repo`, or deleting the branch, locally or on the remote.
- On your own branches almost everything is allowed (amend, rebase, squash, force-push with
  `--force-with-lease`), unless the project's instructions say otherwise.
- A project's own instructions take precedence over these defaults.
