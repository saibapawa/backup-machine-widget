# Contributing

Thanks for helping. Bug reports, ideas and fixes are all welcome.

1. For anything big, open an issue first so we can agree on it before you build it.
2. Fork and clone the repository, then turn on the commit checks once:
   `git config core.hooksPath scripts/hooks`. They need `brew install gitleaks zstd`, and look for
   secrets and personal details before each commit.
3. Make your change with tests. `./build.sh test` and `./build.sh check` must both pass; neither needs an
   Apple developer team.
4. Keep the root helper small. It must never take a path, command or free text, and its check on who is
   calling must not get weaker.
5. If it changes how the card looks, redraw the pictures: run the built app's executable with
   `--render-docs docs/images`. `--render-icon App/Assets.xcassets/AppIcon.appiconset` redraws the icon.
6. Don't use Apple's logos, or its symbols in the icon, and don't commit your Apple team ID.
7. Use your GitHub private email for commits (GitHub → Settings → Emails → **Keep my email
   addresses private**).
8. Open a pull request saying what changed and why. The maintainer approves every change before
   it's merged.

By contributing you agree your work is released under the [MIT license](LICENSE), and to follow the
[code of conduct](CODE_OF_CONDUCT.md).
