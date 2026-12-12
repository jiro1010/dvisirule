#!/bin/sh
#
# Command line tests for dvisirule (v3.x, texlua).
#
# cli.sh path/to/dvisirule.lua
#   STYDIR  a directory where dvisirule.sty is (prepended to TEXINPUTS)

set -u

here=$(cd "$(dirname "$0")" && pwd)
script=$(cd "$(dirname "$1")" && echo "$(pwd)/$(basename "$1")")
TEXINPUTS="${STYDIR:+$STYDIR:}${TEXINPUTS:-}"
export TEXINPUTS

work=$(mktemp -d "${TMPDIR:-/tmp}/dvisirule-cli.XXXXXX")
trap 'rm -fr "$work"' EXIT
cd "$work"
for c in lastpage notable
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
	"$@" > out.log 2> err.log || got=$?
	if [ "$want" = "$got" ]
	then
		npass=$(($npass + 1))
	else
		echo "FAIL $desc: status $got, expected $want"
		cat out.log err.log | sed -e 's/^/  | /'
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
		echo "FAIL $desc"
		cat out.log err.log 2> /dev/null | sed -e 's/^/  | /'
		nfail=$(($nfail + 1))
	fi
}

r="texlua $script"

expect 0 "-h" $r -h
check "-h prints the usage" grep -q 'in.dvi \[out.dvi\]' out.log
expect 0 "--version" $r --version
check "--version prints v3" grep -q 'dvisirule v3' out.log
expect 1 "no args" $r
expect 1 "too many args" $r a.dvi b.dvi c.dvi
expect 1 "unknown option" $r -x lastpage.dvi
check "unknown option message" grep -q 'unknown option -x' err.log
expect 1 "-j without a value" $r lastpage.dvi -j
expect 1 "missing input" $r nonexist.dvi
check "missing input message" grep -q 'No nonexist.dvi' err.log

expect 0 "default output name" $r lastpage.dvi
check "lastpage-si.dvi made" test -s lastpage-si.dvi
expect 0 "shebang" "$script" lastpage.dvi o0.dvi
check "shebang output" cmp -s lastpage-si.dvi o0.dvi

expect 0 "old options ignored" $r -j 2 -t dvitype -c dviconcat \
	-s dviselect -l /nonexist lastpage.dvi o1.dvi
check "old options silently" test ! -s err.log
check "old options output" cmp -s lastpage-si.dvi o1.dvi
expect 0 "old options attached" $r -j2 -tdvitype lastpage.dvi o2.dvi
check "old options attached output" cmp -s lastpage-si.dvi o2.dvi
expect 0 "-v with old options" $r -v -j 2 -l dir lastpage.dvi o3.dvi
check "-v tells -j is ignored" grep -q 'ignored the option -j 2' err.log
check "-v tells -l is ignored" grep -q 'ignored the option -l dir' err.log
check "-v prints the statistics" grep -q 'rules re-drawn' err.log
expect 0 "-- ends the options" $r -- lastpage.dvi o4.dvi
check "-- output" cmp -s lastpage-si.dvi o4.dvi

cp -p lastpage.dvi inplace.dvi
expect 0 "in-place" $r inplace.dvi inplace.dvi
check "in-place output" cmp -s lastpage-si.dvi inplace.dvi
expect 0 "in-place again (no marker left)" $r inplace.dvi inplace.dvi
check "in-place again is a copy" cmp -s lastpage-si.dvi inplace.dvi

expect 0 "no marker" $r notable.dvi o5.dvi
check "no marker is a copy" cmp -s notable.dvi o5.dvi

mkdir -p "dir with space"
# a non-ASCII file name, "nihongo fairu" in Japanese (UTF-8)
jp=$(printf '\346\227\245\346\234\254\350\252\236\040\343\203\225\343\202\241\343\202\244\343\203\253')
cp lastpage.dvi "dir with space/$jp.dvi"
expect 0 "path with spaces and Japanese" $r "dir with space/$jp.dvi"
check "path with spaces output" \
	cmp -s lastpage-si.dvi "dir with space/$jp-si.dvi"

echo "not a dvi" > junk.dvi
expect 2 "not a DVI" $r junk.dvi o6.dvi
check "not a DVI message" grep -q 'not a DVI' err.log
check "not a DVI, no output" test ! -e o6.dvi
head -c 1000 lastpage.dvi > trunc.dvi
expect 2 "truncated DVI" $r trunc.dvi o7.dvi
check "truncated DVI message" grep -q "unexpected end of file" err.log
check "truncated DVI, no output" test ! -e o7.dvi
cp lastpage-si.dvi o8.dvi
expect 2 "truncated DVI keeps the old output" $r trunc.dvi o8.dvi
check "the old output is kept" cmp -s lastpage-si.dvi o8.dvi
expect 2 "output dir does not exist" $r lastpage.dvi nodir/o9.dvi
check "no temporary file left" \
	sh -c '! find . -name "*.dvisirule-tmp" | grep -q .'

echo "pass $npass, fail $nfail"
test $nfail -eq 0
