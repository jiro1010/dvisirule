
---
```
Copyright 2012-2026 Jiro Senju

This package is free software; you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation; either version 2 of the License, or
any later version.

This package is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this package.  If not, see <http://www.gnu.org/licenses/>.
```
---

# dvisirule

Superimpose the covered / hidden or covered `\hline` and `\vline` in a
LaTeX tabular / colortbl environment.

Here *hidden* or *covered* means the unintentionally overwritten
`\hline`s and `\vline`s in a tabular.
They are surely drawn but other things such as a row background color
painted after hide them unintentionally.
See the example in `dvisirule.pdf`.

This package provides `dvisirule.sty` and `dvisirule` command.
The command is a `texlua` script, `dvisirule.lua`, and requires nothing
but TeX Live (texlua). It runs on Linux, Windows and others.


## Compile & Install

```
$ make -s Dir=/tmp/dsr
```

Then you will get these files (and `dvisirule.pdf`).

```
/tmp/dsr/dvisirule.lua
/tmp/dsr/dvisirule.sty
```

You can make `dvisirule.sty` by `latex dvisirule.ins` too.
`dvisirule.lua` needs no compilation. `make test` runs the regression
tests under `tests/`.

### Linux and others

```
$ make InstallBase=/tmp/dsr/texmf-dist install
```

Here `${InstallBase}` is a make-variable which is referred by other make-variables.

```
InstallSty    ?= ${InstallBase}/tex/latex/dvisirule
InstallScript ?= ${InstallBase}/scripts/dvisirule
InstallBin    ?= ${InstallBase}/bin
```

and the files will be installed to these dirs.

```
${InstallSty}/dvisirule.sty
${InstallScript}/dvisirule.lua
${InstallBin}/dvisirule -> ${InstallScript}/dvisirule.lua
```

`${InstallBin}/dvisirule` is a symbolic link to the script. Put it in
`$PATH`, or make the link in a directory in `$PATH`, such as the `bin`
directory of TeX Live. Run `mktexlsr` (`texhash`) if needed.

### Windows (TeX Live)

Copy the files as below, then run `mktexlsr`.

```
dvisirule.sty -> texmf-local\tex\latex\dvisirule\
dvisirule.lua -> texmf-local\scripts\dvisirule\
```

Now you can run it by `runscript dvisirule a.dvi a.dvi`.
To run it simply by `dvisirule`, copy `runscript.exe` in the `bin`
directory of TeX Live (e.g. `bin\windows`) to `dvisirule.exe` in the
same directory. Of course, `texlua path\to\dvisirule.lua` works too.


## Usage

`sitabular` environment is a wrapper of `tabular`, and all the syntax
is kept. You can use it by simply replacing `tabular` by `sitabular`.

`a.tex`

> `\usepackage{dvisirule}`

> `\begin{sitabular} ... \end{sitabular}`

and then

```
$ latex a.tex
$ dvisirule a.dvi a.dvi
$ dvipdfmx a.dvi
```

The output file can be the same as the input file. When the DVI contains
no `sitabular`, the output is a copy of the input, so you can run
`dvisirule` unconditionally. `dvisirule -h` shows the options.

For more details, refer to `dvisirule.pdf` and other source files.


## Changes in v3.0

- `dvisirule` is rewritten in texlua, and runs on Windows too.
  `sh`, `awk`, `make`, `dvitype`, `dviselect`, `dviconcat` and the C
  program (`dvisirule-bin`) are not used anymore.
- `.sirule` file is not written nor read anymore.
- The options of v2.x (`-j`, `-t`, `-c`, `-s` and `-l`) are accepted and
  ignored. The environment variables `DVITYPE`, `DVISELECT`, `DVICONCAT`
  and `TMPDIR` are not used.
- A color pushed in the previous page is kept for the rules. v2.x drew
  them in black.
- The files are installed in the TDS layout.


## Supported TeX Distribution

`dvisirule` is developed and tested on TeX Live 2026, on Linux.
It requires texlua of LuaTeX 1.10 or later (TeX Live 2019 or later).
The pTeX/upTeX fonts (JFM) are supported experimentally, and the
vertical writing is not supported.
