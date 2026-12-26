# Contributing

Contributions are welcome — issues, fixes and new panels alike.

**Every PR is tested personally**, by hand, on a real Plasma 6 Wayland session before it
is merged. That means a round trip and some latency; it also means a PR that cannot be run
cannot be reviewed. Say in the description what you changed and what you actually tried.

## Design

The look is [serpantinum](https://github.com/ilyamiro/serpantinum)'s and new work should
stay recognisably within it. Reuse what is already here — the controls in
`services/reusables/`, the fonts and spacing of the surface you are extending — rather than
bringing a new idiom in beside them. A panel that reads as alien next to the others will be
sent back on looks alone, even if it works.

Creative freedom inside that is fine, and welcome. KDE's backends differ enough from
upstream's that several panels here have no counterpart there; if something has to work
differently on Plasma, make it work and say why.

Two hard rules:

- **No hardcoded colours.** Take them from `services/theme/`: a `MatugenColors` instance for
  anything on the ported surfaces, since it resolves each role for both the wallpaper palette
  and the 94 static themes, which carry their own. Reach into the `Colors` singleton directly
  only when you know which of the two you want — `md3` and `palette` are the matugen side, and
  not every role of theirs maps onto a static theme's. Literals break both, and the live
  theme picker with them.
- **New QML files need a `qmldir` entry** in their directory, or the type does not exist
  until the next restart.

## Before you open a PR

Run both over anything you touched. They must be the **Qt 6** builds — a Qt 5 `qmlcachegen`
or `qmllint` does not understand Qt 6 QML and rejects valid files. Some distros keep them
off `PATH` or ship both; on Arch they are `/usr/lib/qt6/qmlcachegen` and
`/usr/lib/qt6/bin/qmllint`.

```bash
qmlcachegen -o /tmp/check.qmlc path/to/File.qml
```

```bash
qmllint -I . path/to/File.qml
```

`qmlcachegen` catches syntax errors (it needs a real output path — `/dev/null` makes it
fail); `qmllint` resolves property names. Neither checks the right-hand side of a binding,
so a typo'd colour or a missing property compiles clean and renders black at runtime —
reload the shell and look at it:

```bash
qs ipc -p ~/.config/quickshell/serpantinum-kde/shell.qml call topbar forceReload
```

Or let it happen on every save. `./install.sh dev` syncs this checkout into the installed
tree and reloads, so the shell keeps running as `qs -c serpantinum-kde` — which is what the
global shortcuts name, and what Settings → Update needs. Running the checkout directly with
`qs -p` works too, but then no instance answers to that config name and every IPC shortcut
silently does nothing. Leave the dev loop in its own terminal; Ctrl-C stops it.

## Commits and PRs

Short subject lines. A body is welcome whenever there is something worth saying — the why, a
trade-off, something that surprised you. Just keep it proportionate: a one-line fix does not
need three paragraphs, and nobody is grading the prose.

One concern per PR, please — a new bar fix/style and a new panel are much easier to test as
two. Rebase on `main` rather than merging it in.

## Licence

AGPL-3.0-or-later. By contributing you agree your work ships under it. If you port code from
another project, add it to [NOTICE](NOTICE) with its licence and a link.
