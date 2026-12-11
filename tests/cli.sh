#!/bin/sh
#
# Command line tests for the sh version of dvisirule (v2.2 + fixes).
#
# cli.sh dvisirule-script library-dir
#   STYDIR  a directory where dvisirule.sty is (prepended to TEXINPUTS)
#
# Runs the script by both "sh" and "bash" (the latter must work too).

set -u

here=$(cd "$(dirname "$0")" && pwd)
script=$(cd "$(dirname "$1")" && echo "$(pwd)/$(basename "$1")")
lib=$(cd "$2" && pwd)
TEXINPUTS="${STYDIR:+$STYDIR:}${TEXINPUTS:-}"
export TEXINPUTS

work=$(mktemp -d "${TMPDIR:-/tmp}/dvisirule-cli.XXXXXX")
trap 'rm -fr "$work"' EXIT
cd "$work"
# a private TMPDIR, to check that dvisirule leaves nothing there
TMPDIR="$work/tmp"
export TMPDIR
mkdir "$TMPDIR"
for c in lastpage notable colors
do
	cp "$here/cases/$c.tex" .
	latex -interaction=nonstopmode -halt-on-error $c.tex > /dev/null
done

npass=0
nfail=0
# expect <status> <description> <command...>
expect()
{
	want=$1 desc=$2
	shift 2
	got=0
	"$@" > out.log 2>&1 || got=$?
	if [ "$want" = "$got" ] ||
	   { [ "$want" = "!0" ] && [ "$got" -ne 0 ]; }
	then
		npass=$(($npass + 1))
	else
		echo "FAIL [$sh] $desc: status $got, expected $want"
		sed -e 's/^/  | /' out.log
		nfail=$(($nfail + 1))
	fi
}
# check <description> <test-expression...>
check()
{
	desc=$1
	shift
	if "$@"
	then
		npass=$(($npass + 1))
	else
		echo "FAIL [$sh] $desc"
		nfail=$(($nfail + 1))
	fi
}

for sh in sh bash
do
	r="$sh $script"
	rm -f *-si.dvi o*.dvi

	expect 0 "-h" $r -h
	check "-h prints DVITYPE" grep -q 'DVITYPE' out.log
	expect 1 "no args" $r
	expect 1 "too many args" $r -l "$lib" a.dvi b.dvi c.dvi
	expect 1 "missing input" $r -l "$lib" nonexist.dvi
	check "missing input message" grep -q 'No nonexist.dvi' out.log
	expect 1 "-j 0" $r -j 0 -l "$lib" lastpage.dvi
	expect 1 "-j x" $r -j x -l "$lib" lastpage.dvi
	expect 1 "library not found" env TEXINPUTS=/nonexist \
		$r -l /nonexist lastpage.dvi
	check "library not found message" grep -q 'not found' out.log

	expect 0 "default output name" $r -l "$lib" lastpage.dvi
	check "lastpage-si.dvi made" test -s lastpage-si.dvi
	expect 0 "-j 2 -l" $r -j 2 -l "$lib" lastpage.dvi o1.dvi
	expect 0 "-j2 attached" $r -j2 -l "$lib" lastpage.dvi o2.dvi
	expect 0 "-s -t -c -l" $r -s dviselect -t dvitype -c dviconcat \
		-l "$lib" lastpage.dvi o3.dvi
	check "o1 = o2 = o3" sh -c 'cmp -s o1.dvi o2.dvi && cmp -s o1.dvi o3.dvi'
	expect 2 "-s with a bad command" $r -s /nonexist/dviselect \
		-l "$lib" lastpage.dvi o4.dvi
	check "no output left on failure" test ! -e o4.dvi
	expect 0 "DVISELECT env" env DVISELECT=dviselect \
		$r -l "$lib" lastpage.dvi o5.dvi

	expect 0 "empty .sirule" $r -l "$lib" notable.dvi o6.dvi
	check "empty .sirule copies" cmp -s notable.dvi o6.dvi

	expect 0 "cmyk/rgb colors" $r -l "$lib" colors.dvi o7.dvi
	check "nothing left in TMPDIR" test -z "$(ls -A "$TMPDIR")"
done

echo "pass $npass, fail $nfail"
test $nfail -eq 0
