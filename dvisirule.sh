#!/bin/sh
#
# Copyright (C) 2012-2022 Jiro Senju
#
# This package is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# any later version.
#
# This package is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this package.  If not, see <http://www.gnu.org/licenses/>.
#

# Superimpose the hidden or covered `\hline` and `\vline` in a LaTeX
# tabular / colortbl environment.

set -eu

usage()
{
	cat <<- EOF
	$(basename $0) [option] in.dvi [out.dvi]
	option:
		-j jobs
		   number of jobs in parallel.
		   a job means handling the extracted page.
		   default: the number of processors online
		-t dvitype-cmd
		   'dvitype' command.
		   default: dvitype or \$DVITYPE
		-c dviconcat-cmd
		   'dviconcat' command.
		   default: dviconcat or \$DVICONCAT
		-s dviselect-cmd
		   'dviselect' command.
		   default: dviselect or \$DVISELECT
		-l library-dir
		   library path where dvisirule-bin, \*.awk and \*.mk
		   are located.
		   default: a dir kpsewhich(1) returned.
			if you set "library-dir" by this option, then
			"kpsewhich -path \"library-dir\"" is used.
	out.dvi defaults to in-si.dvi.
	When in.sirule is empty, in.dvi is copied to out.dvi as is.
	Also this command creates a temporary directory under \$TMPDIR
	or /tmp. For details, refer to dvisirule.pdf.
	exit status: 0 success, 1 usage or input error, 2 processing error.
	EOF
}

me=$(basename "$0")
die() # msg...
{
	echo "$me:" "$@" 1>&2
	exit 1
}

jobs=0
dvitype=${DVITYPE:-dvitype}
dviconcat=${DVICONCAT:-dviconcat}
dviselect=${DVISELECT:-dviselect}
libdir=""
# posix compliant builtin.
# never 'shift' in this loop, getopts tracks the position by OPTIND.
while getopts j:t:c:s:l:h i
do
	case $i in
	j)	case "$OPTARG" in
		''|*[!0-9]*|0*)
			die Bad arg -j "$OPTARG"
			;;
		esac
		jobs="$OPTARG"
		;;
	t)	dvitype="$OPTARG"
		;;
	c)	dviconcat="$OPTARG"
		;;
	s)	dviselect="$OPTARG"
		;;
	l)	libdir="$OPTARG"
		;;
	h)	usage
		exit 0
		;;
	*)	usage 1>&2
		exit 1
		;;
	esac
done
shift $(($OPTIND - 1))
case $# in
1|2)	;;
*)	usage 1>&2
	exit 1
	;;
esac

find_lib() # file
{
	r=""
	if [ -n "$libdir" ]
	then
		r=$(kpsewhich -path "$libdir" "$1") || :
	fi
	test -n "$r" ||
	r=$(kpsewhich "$1") || :
	test -n "$r" || die "$1" not found by kpsewhich
	echo "$r"
}

pgnum="$(find_lib dvisirule-pgnum.awk)"
expg="$(find_lib dvisirule-expg.mk)"
marker="$(find_lib dvisirule-marker.awk)"
sirule="$(find_lib dvisirule-bin)"

# find the input file
test -f "$1" || die No "$1"
f=$(realpath "$1")
d=$(dirname "$f")
b=$(basename "$f" .dvi)
tables="$d/$b.sirule"
test -e "$tables" || die No "$tables"

# decide the output file
out="$d/$b-si.dvi"
if [ $# -eq 2 ]
then
	out=$(realpath -m "$2")
fi

# no need to handle it, but make the output file
if [ ! -s "$tables" ]
then
	test "$f" = "$out" || cp -p "$f" "$out"
	exit 0
fi

d="${TMPDIR:-/tmp}"
test -d "$d" || die "$d" is not a directory
tmp="$d/$me.$$"
mkdir "$tmp"
# remove the temporary dir always, and the incomplete output on failure
cleanup()
{
	rc=$?
	cd /
	rm -fr "$tmp"
	if [ $rc -ne 0 ] && [ "$f" != "$out" ]
	then
		rm -f "$out"
	fi
	exit $rc
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cd "$tmp"

# parallel processing per page
if [ $jobs -eq 0 ]
then
	jobs=$(getconf _NPROCESSORS_ONLN)
fi

# which pages to handle?
npages=$("$dvitype" -max-pages=1 "$f" |
	grep -F totalpages= |
	sed -e 's/^.*totalpages=//')
test -n "$npages" || die cannot get the number of pages by "$dvitype"
uniq "$tables" |
awk -v npages=$npages -f "$pgnum" |
tee tables2 |
xargs -r make -s -j$jobs -f "$expg" \
	DVITYPE="$dvitype" \
	Input="$f" \
	Marker="$marker" \
	SIRULE="$sirule" \
	DVISELECT="$dviselect" ||
exit 2

# concatenate all pages
err=0
"$dviconcat" -o "$out" $(cat tables2) 2> err ||
err=$?
if [ $err -ne 0 ]
then
	grep -vx 'Wrote [0-9]* pages, [0-9]* bytes' err 1>&2 || :
	exit 2
fi

exit 0
