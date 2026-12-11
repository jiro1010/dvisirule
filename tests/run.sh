#!/bin/sh
#
# Regression tests for dvisirule.
#
# run.sh [-c command] [-o dump-dir] [-e expected-dir] [case ...]
#   -c command       the dvisirule command to test (default: dvisirule)
#   -o dump-dir      store the dumps (<case>.dump) of the outputs there
#   -e expected-dir  compare the dumps with <expected-dir>/<case>.dump
#   case             names of tests/cases/*.tex (default: all)
#
# Environment:
#   STYDIR  a directory where dvisirule.sty is (prepended to TEXINPUTS)
#
# For each case: latex, then dvisirule, then checks
#   - exit status 0 and the output file exists
#   - the number of pages is kept
#   - no "sirule" special is left
#   - the output draws at least as many rules as the input
#   - (-e) the dump is identical to the expected one
#
# To compare two implementations on the same machine:
#   run.sh -c /path/to/old/dvisirule -o /tmp/old
#   run.sh -c /path/to/new/dvisirule -e /tmp/old
# Note that the expected dumps under tests/expected depend on the TeX Live
# version (fonts, papersize specials and others).

set -eu

here=$(cd "$(dirname "$0")" && pwd)
cmd=dvisirule
dumpdir=""
expdir=""
while getopts c:o:e: i
do
	case $i in
	c)	cmd="$OPTARG";;
	o)	dumpdir="$OPTARG";;
	e)	expdir="$OPTARG";;
	*)	sed -n '3,9p' "$0" 1>&2; exit 1;;
	esac
done
shift $(($OPTIND - 1))

abspath() { (cd "$(dirname "$1")" && echo "$(pwd)/$(basename "$1")"); }
case "$cmd" in
*/*)	cmd=$(abspath "$cmd");;
esac
test -n "$dumpdir" && mkdir -p "$dumpdir" && dumpdir=$(cd "$dumpdir" && pwd)
test -n "$expdir" && expdir=$(cd "$expdir" && pwd)

if [ $# -eq 0 ]
then
	set -- $(cd "$here/cases" && ls *.tex | sed -e 's/\.tex$//')
fi

TEXINPUTS="${STYDIR:+$STYDIR:}${TEXINPUTS:-}"
export TEXINPUTS
dump="texlua $here/dvidump.lua"

work=$(mktemp -d "${TMPDIR:-/tmp}/dvisirule-test.XXXXXX")
trap 'rm -fr "$work"' EXIT
cd "$work"

npass=0
nfail=0
fail() # case msg...
{
	c="$1"; shift
	echo "FAIL $c:" "$@"
	nfail=$(($nfail + 1))
}

for c in "$@"
do
	cp "$here/cases/$c.tex" .
	if ! latex -interaction=nonstopmode -halt-on-error "$c.tex" > "$c.latex.log" 2>&1
	then
		fail $c latex; tail -5 "$c.latex.log"; continue
	fi
	cp -p "$c.dvi" "$c.dvi.save"
	rc=0
	$cmd "$c.dvi" "$c-si.dvi" > "$c.run.log" 2>&1 || rc=$?
	if [ $rc -ne 0 ] || [ ! -s "$c-si.dvi" ]
	then
		fail $c "exit status $rc"; cat "$c.run.log"; continue
	fi
	if ! cmp -s "$c.dvi" "$c.dvi.save"
	then
		fail $c "the input file was modified"; continue
	fi
	$dump "$c.dvi" > "$c.in.dump"
	if ! $dump "$c-si.dvi" > "$c.dump" 2> "$c.dump.err"
	then
		fail $c "broken output DVI"; cat "$c.dump.err"; continue
	fi
	pin=$(grep -c '^page' "$c.in.dump" || :)
	pout=$(grep -c '^page' "$c.dump" || :)
	rin=$(grep -c '^r ' "$c.in.dump" || :)
	rout=$(grep -c '^r ' "$c.dump" || :)
	ok=1
	test "$pin" -eq "$pout" ||
	{ fail $c "pages $pin -> $pout"; ok=0; }
	! grep -q '^x .*sirule' "$c.dump" ||
	{ fail $c "sirule special is left"; ok=0; }
	test "$rout" -ge "$rin" ||
	{ fail $c "rules $rin -> $rout"; ok=0; }
	if [ -n "$expdir" ]
	then
		if ! diff -u "$expdir/$c.dump" "$c.dump" > "$c.diff" 2>&1
		then
			fail $c "differs from $expdir/$c.dump"
			head -20 "$c.diff"
			ok=0
		fi
	fi
	test -n "$dumpdir" && cp "$c.dump" "$dumpdir/"
	if [ $ok -eq 1 ]
	then
		echo "ok   $c (pages $pout, rules $rin -> $rout)"
		npass=$(($npass + 1))
	fi
done

echo "pass $npass, fail $nfail"
test $nfail -eq 0
