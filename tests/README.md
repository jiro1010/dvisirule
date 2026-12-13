# dvisirule tests

| file | purpose |
|---|---|
| `dvidump.lua` | dumps a DVI as a canonical list of drawing events (texlua) |
| `run.sh` | regression tests: latex -> dvisirule -> checks / dump comparison |
| `cli.sh` | command line tests of the texlua version (v3.x) |
| `cases/*.tex` | test documents |
| `expected/*.dump` | expected dumps (identical between v2.3 and v3.0, except `crosspage`) |

## dvidump.lua

```
texlua dvidump.lua file.dvi
```

One event per line, in drawing order:

```
page <n>
c <font>@<size> <code> <h> <v> <color>     character
r <h> <v> <height> <width> <color>         rule (only if visible)
x <h> <v> <special>                        non-color, non-empty special
```

`<color>` is the top of the color stack (`color push ...` / `pdf:bcolor ...`,
`-` for the default).  Positions are computed from the TFM widths, exactly
as `dvitype` does.  Byte offsets, font numbers, NOPs, empty specials and
how the movements are encoded are not part of the output, so two DVI files
drawing the same things in the same order give the same dump.  The drawing
order matters, since dvisirule exists to change it.

## Test cases

| case | checks |
|---|---|
| `lastpage` | the last page is kept when only the 2nd-to-last page has a table (bug A1) |
| `colors` | rgb / cmyk `\arrayrulecolor`, longer than 64 bytes in total (bug A2) |
| `bcolor` | `pdf:bcolor [g]` / `pdf:bcolor [r g b]` specials (bug A4) |
| `notable` | empty `.sirule`: the output is a copy of the input |
| `t_demo` | the demo in the package (without `fonts.tex`) |
| `longtable` | `silongtable` across 3 pages |
| `crosspage` | a color pushed in the previous page is kept (v2.x drew the rules in black, so v2.x fails this case) |
| `nested` | `sitabular` in `sitabular` |

## Usage

```
# test dvisirule.lua
STYDIR=/path/to/sty ./run.sh -c /path/to/dvisirule.lua -e expected
STYDIR=/path/to/sty ./cli.sh /path/to/dvisirule.lua

# compare two implementations on the same machine
STYDIR=... ./run.sh -c old-dvisirule -o /tmp/old
STYDIR=... ./run.sh -c new-dvisirule -e /tmp/old

# v2.x needs .sirule, which dvisirule.sty of v3.x does not write.
# compile by the old sty once, and give the same DVIs to both.
STYDIR=old-sty-dir ./run.sh -c old-dvisirule -o /tmp/old -k /tmp/dvi
./run.sh -c /path/to/dvisirule.lua -e /tmp/old -d /tmp/dvi
```

`make test` in the top directory runs both `run.sh` and `cli.sh`.

`-c` takes a single command; wrap options in a small script when needed.

`expected/` was made on TeX Live 2023 (Debian).  Some lines (fonts,
`papersize` and backend specials) depend on the TeX Live version, so on
another version regenerate them with the old implementation first and
compare the new one against those.
