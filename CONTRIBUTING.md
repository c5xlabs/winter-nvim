# Contributing

## Read first

- [context/patterns.md](./context/patterns.md): adding a feature, an action, a config option, or a seam to the outside
  world, or changing what the README or the help says
- [context/dashboard-windows.md](./context/dashboard-windows.md): changing how the dashboard's panes look, move, take
  focus, or close
- [context/verification/index.md](./context/verification/index.md): planning how a change will be verified, or verifying
  it

## Delivery

- **Landing**: pull request, with bypass. Maintainers push to `master` directly, since few people write here; everyone
  else opens a pull request.
- **History**: linear and rebased, so each commit is one complete change. GitHub does not protect `master`.
- **Required checks**: none enforced by GitHub. The `Lint` job and the `Test` jobs, on stable and nightly Neovim, run on
  every push and pull request; a maintainer runs the same checks before pushing.

## Commit messages

Conventional Commits with the scope `winter-nvim`.

## Checks

A change passes the verification methods in [context/verification/matrix.md](./context/verification/matrix.md) before it
lands. Those methods follow winter-canon's
[verifiability matrix](https://github.com/c5xlabs/winter-canon/blob/master/verifiability-matrix.md) convention, which
governs how a repository declares them.
