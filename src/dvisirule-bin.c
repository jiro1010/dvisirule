/*
 * Copyright (C) 2012-2022 Jiro Senju
 *
 * This package is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * any later version.
 *
 * This package is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.	See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this package.  If not, see <http://www.gnu.org/licenses/>.
 */

#ifdef HAVE_CONFIG_H
#include "config.h"
#endif

#ifdef HAVE_ARPA_INET_H
#include <arpa/inet.h>
#elif defined(HAVE_NETINET_IN_H)
#include <netinet/in.h>
#else
/* What can I do? */
#endif

#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <err.h>
#include <errno.h>

#ifdef HAVE_FCNTL_H
#include <fcntl.h>
#else
/* What can I do? */
#endif

#ifdef HAVE_LIMITS_H
#include <limits.h>
#else
/* What can I do? */
#endif

#include <stdio.h>

#ifdef HAVE_STDLIB_H
#include <stdlib.h>
#else
/* What can I do? */
#endif

#ifdef HAVE_STRING_H
#include <string.h>
#else
/* What can I do? */
#endif

#ifdef HAVE_UNISTD_H
#include <unistd.h>
#else
/* What can I do? */
#endif

#if HAVE_MALLOC != 1 || HAVE_MEMSET != 1 || HAVE_MMAP != 1 || HAVE_REALLOC != 1
#error malloc/memset/mmap/realloc unimplemented?
#endif

#include "dvi.h"

/* ---------------------------------------------------------------------- */

#if 0
#define Dpri(fmt, ...)	fprintf(stderr, fmt, ##__VA_ARGS__)
#else
#define Dpri(fmt, ...)	do {} while (0)
#endif

/* exit with failure, never with errno which may be zero */
#define Errx(cond, fmt, args...) \
	if (cond) \
		errx(EXIT_FAILURE, "%s:%d: " fmt, __func__, __LINE__, ##args)
#define Err(cond, str) Errx(cond, "%s %m", str)

#define ExpandStep	25

struct dvifile {
	int fd;
	unsigned char *p;
	unsigned int sz;
} src, dst;

/* ---------------------------------------------------------------------- */

/*
 * single SETRULE/PUTRULE with its color and coordinate.
 * the buffer p[] is allocated dynamically, since the length of the color
 * special is unknown (cmyk specials are longer than 64 bytes in total).
 */
struct path {
	unsigned int seq;	/* order of appearance, makes qsort stable */
	int n, cap;		/* used and allocated length of p[] */
	int color, colorlen;	/* body of the color special in p[] */
	int bcolor;		/* pushed by pdf:bcolor, popped by pdf:ecolor */
	unsigned char p[];
};

static struct path *path_new(int cap)
{
	struct path *path;

	path = malloc(sizeof(*path) + cap);
	Err(!path, "malloc");
	path->seq = 0;
	path->n = 0;
	path->cap = cap;
	path->color = 0;
	path->colorlen = 0;
	path->bcolor = 0;
	return path;
}

/* returns the place to write len bytes, and advances */
static unsigned char *p_reserve(struct path *path, int len)
{
	unsigned char *p;

	Errx(path->n + len > path->cap, "%d + %d > %d",
	     path->n, len, path->cap);
	p = path->p + path->n;
	path->n += len;
	return p;
}

/*
 * the total length of XXX1..XXX4 at offset, and the offset of its body.
 */
static unsigned int xxx_len(unsigned int offset, unsigned int *body)
{
	unsigned int k, l, i;
	unsigned char op;

	Errx(offset >= src.sz, "offset %u >= %u", offset, src.sz);
	op = src.p[offset];
	Errx(op < XXX1 || op > XXX4, "0x%x at %u is not xxx", op, offset);
	k = op - XXX1 + 1;
	l = 0;
	for (i = 0; i < k; i++)
		l = (l << 8) | src.p[offset + 1 + i];
	Errx(offset + 1 + k + l > src.sz, "xxx at %u exceeds the file", offset);
	if (body)
		*body = offset + 1 + k;
	return 1 + k + l;
}

static void p_push(struct path *path)
{
	*p_reserve(path, 1) = PUSH;
}

static void p_pop(struct path *path)
{
	*p_reserve(path, 1) = POP;
}

static int dvi_move(unsigned char *p, unsigned char op, int v)
{
	int n;
	union {
		int v;
		unsigned char a[sizeof(int)];
	} u;

	Dpri("%p, 0x%x, %d\n", p, op, v);
	if (!v)
		return 0;

	u.v = htonl(v);
	n = 5;
	*p++ = op + 3;
	memcpy(p, u.a + 0, 4);

	return n;
}

static void p_moveto(struct path *path, int h, int v)
{
	unsigned char buf[10];
	int n;

	n = dvi_move(buf, RIGHT1, h);
	n += dvi_move(buf + n, DOWN1, v);
	memcpy(p_reserve(path, n), buf, n);
}

/* the default color when no color special is in effect */
static unsigned char defcolor[] = "\xef\x11" "color push gray 0";

static int p_pushcolor_len(unsigned int offset)
{
	if (offset)
		return xxx_len(offset, NULL);
	return sizeof(defcolor) - 1;
}

static void p_pushcolor(struct path *path, unsigned int offset)
{
	unsigned char *p, *s;
	unsigned int len, body;

	if (offset) {
		s = src.p + offset;
		len = xxx_len(offset, &body);
		body -= offset;
	} else {
		s = defcolor;
		len = sizeof(defcolor) - 1;
		body = 2;
	}
	p = p_reserve(path, len);
	memcpy(p, s, len);
	path->color = (p - path->p) + body;
	path->colorlen = len - body;
	path->bcolor = path->colorlen >= 10
		&& !memcmp(path->p + path->color, "pdf:bcolor", 10);
}

static void p_rule(struct path *path, unsigned int offset)
{
	unsigned char *p;
	const unsigned int len = 1 + 4 + 4;

	Errx(offset + len > src.sz, "rule at %u exceeds the file", offset);
	Errx(src.p[offset] != SETRULE && src.p[offset] != PUTRULE,
	     "0x%x at %u is not a rule", src.p[offset], offset);
	p = p_reserve(path, len);
	/* no setrule since it moves the current-point */
	*p++ = PUTRULE;
	memcpy(p, src.p + offset + 1, len - 1);
}

#define PopColorLen	(1 + 1 + 10)	/* "pdf:ecolor" is the longer */
static void p_popcolor(struct path *path)
{
	static unsigned char pop[] = "\xef\x09" "color pop",
		ecolor[] = "\xef\x0a" "pdf:ecolor";
	unsigned char *s;
	unsigned int len;

	if (path->bcolor) {
		s = ecolor;
		len = sizeof(ecolor) - 1;
	} else {
		s = pop;
		len = sizeof(pop) - 1;
	}
	memcpy(p_reserve(path, len), s, len);
}

/* ---------------------------------------------------------------------- */

/* all SETRULE/PUTRULE in a page */
struct page {
	unsigned int total, cur;
	int h, v;
	/* to be qsort-able, use array instead of list */
	struct path **path;
};

static int page_init(struct page *page)
{
	page->total = ExpandStep;
	page->cur = 0;
	page->path = malloc(sizeof(*page->path) * page->total);
	Err(!page->path, "malloc");
	return 1;
}

static void page_reinit(struct page *page)
{
	unsigned int i;

	for (i = 0; i < page->cur; i++)
		free(page->path[i]);
	page->cur = 0;
}

static int path_append(struct page *page, struct path *path)
{
	struct path **p;

	if (page->cur + 1 >= page->total) {
		/* expand */
		page->total += ExpandStep;
		p = realloc(page->path, sizeof(*page->path) * page->total);
		Err(!p, "realloc");
		page->path = p;
	}
	path->seq = page->cur;
	page->path[page->cur++] = path;

	return 0;
}

/*
 * descending order of the color special string, as v2.2 did.
 * the rules in the same color keep their order of appearance.
 */
static int color_sort(const void *__a, const void *__b)
{
	const struct path *a = *(const struct path * const *)__a,
		*b = *(const struct path * const *)__b;
	int l, m;

	m = a->colorlen < b->colorlen ? a->colorlen : b->colorlen;
	l = memcmp(a->p + a->color, b->p + b->color, m);
	if (!l)
		l = a->colorlen - b->colorlen;
	if (l > 0)
		return -1;
	if (l < 0)
		return 1;
	return a->seq < b->seq ? -1 : (a->seq > b->seq);
}

static void page_write(int fd, struct page *page)
{
	int i, n;
	struct path *path, *origin;
	ssize_t ssz;

	origin = path_new(1 + 5 + 5);
	p_push(origin);
	p_moveto(origin, -page->h, -page->v);
	ssz = write(fd, origin->p, origin->n);
	Err(ssz != origin->n, "write");

	n = page->cur;
	qsort(page->path, n, sizeof(*page->path), color_sort);
	for (i = 0; i < n; i++) {
		path = page->path[i];
		ssz = write(fd, path->p, path->n);
		Err(ssz != path->n, "write");
	}

	origin->n = 0;
	p_pop(origin);
	ssz = write(fd, origin->p, origin->n);
	Err(ssz != origin->n, "write");
	free(origin);
}

/* ---------------------------------------------------------------------- */

static void postamble(unsigned int last, unsigned int ofbop, unsigned int srcsz)
{
	unsigned int post, prev;
	ssize_t ssz;
	int n;

	Errx(src.p[last] != POST, "last %u, 0x%x expects 0x%x",
	     last, src.p[last], POST);
	Dpri("last %u, 0x%x\n", last, last);
	post = lseek(dst.fd, 0, SEEK_CUR);
	ssz = write(dst.fd, src.p + last, 1);
	Err(ssz != 1, "write");
	last++;
	ofbop = htonl(ofbop);
	ssz = write(dst.fd, &ofbop, 4);
	Err(ssz != 4, "write");
	last += 4;
	ssz = write(dst.fd, src.p + last, 4 * 6);
	Err(ssz != 4 * 6, "write");
	last += 4 * 6;

	prev = last;
	while (src.p[last] != POSTPOST) {
		n = 0;
		switch (src.p[last]) {
		case FNTDEF4:
			n++;
			/* fallthrough */
		case FNTDEF3:
			n++;
			/* fallthrough */
		case FNTDEF2:
			n++;
			/* fallthrough */
		case FNTDEF1:
			n++;
			break;
		default:
			Errx(src.p[last], "0x%x at %u(0x%x)",
			     src.p[last], last, last);
		}
		Dpri("last %u(0x%x), n %d\n", last, last, n);
		n += 4 * 3 + 1 + 1;
		n += src.p[last + n] + 1;
		Dpri("n %d\n", n);
		last += n;
	}
	ssz = write(dst.fd, src.p + prev, last - prev);
	Err(ssz != last - prev, "write");

	/* post_post */
	Dpri("last %u, 0x%x\n", last, last);
	Errx(src.p[last] != POSTPOST, "last %u, 0x%x expects 0x%x",
	     last, src.p[last], POSTPOST);
	ssz = write(dst.fd, src.p + last, 1);
	Err(ssz != 1, "write");
	last++;
	post = htonl(post);
	ssz = write(dst.fd, &post, 4);
	Err(ssz != 4, "write");
	last += 4;
	ssz = write(dst.fd, src.p + last, srcsz - last);
	Err(ssz != srcsz - last, "write");
}

/*
 * in dvi, all offsets are represented in 32 bits.
 * it means no 'long', 'long long', or 'loff_t' are necessary.
 */

int main(int argc, char *argv[])
{
	int e, n, h, v;
	unsigned int height, width, hpx, wpx, last;
	/* offsets */
	unsigned int ofbop, ofcolor, ofrule, ofeop, ofline;
	char cmd[BUFSIZ], op[BUFSIZ], *cmdp, c;
	struct stat st;
	struct path *path;
	struct page page;
	ssize_t ssz;

	if (argc != 3)
		errx(EXIT_FAILURE, "usage: %s in.dvi out.dvi < marker-output",
		     argv[0]);

	src.fd = open(argv[1], O_RDONLY);
	Err(src.fd < 0, argv[1]);

	last = 0;
	e = fstat(src.fd, &st);
	Err(e, argv[1]);
	src.sz = st.st_size;
	src.p = mmap(NULL, st.st_size, PROT_READ | PROT_WRITE, MAP_PRIVATE,
		     src.fd, 0);
	Err(src.p == MAP_FAILED, argv[1]);

	dst.fd = open(argv[2], O_WRONLY | O_CREAT | O_TRUNC, 0644);
	Err(dst.fd < 0, argv[2]);

	page_init(&page);
	while (1) {
		/* read the output of marker.awk */
		cmdp = fgets(cmd, sizeof(cmd), stdin);
		if (!cmdp)
			break;

		if (*cmdp == 'h') {
			/*
			 * depends on the TeX version or variant?
			 * h=-31 v=176 <offset>:color_push_gray_0
			 * <offset>: putrule height 26214, width 2290850
			 * (2x146 pixels)
			 * the color part is any single token (marker.awk
			 * replaced the spaces by '_'), such as
			 * <offset>:pdf:bcolor_[0_0_1]. only the offset is used.
			 */
			n = sscanf(cmdp, "h=%d v=%d "
				   "%u:%*s "
				   "%u: %s height %u, width %u "
				   "(%ux%u pixels)",
				   &h, &v,
				   &ofcolor,
				   &ofrule, op,
				   &height, &width,
				   &hpx, &wpx);
			Errx(n != 9, "n %d, %s", n, cmdp);

			path = path_new(1 + 5 + 5 + p_pushcolor_len(ofcolor)
					+ 9 + PopColorLen + 1);
			p_push(path);
			p_moveto(path, h, v);
			p_pushcolor(path, ofcolor);
			p_rule(path, ofrule);
			p_popcolor(path);
			p_pop(path);
			path_append(&page, path);
		} else if (!strncmp(cmdp, "bop", 3)) {
			/* bop <offset>: beginning of page 1 */
			n = sscanf(cmdp, "bop %u: beginning %s",
				   &ofbop, op);
			Errx(n != 2, "n %d, %s", n, cmdp);
		} else if (!strncmp(cmdp, "bol", 3)
			   || !strncmp(cmdp, "eol", 3)) {
			/* bol <offset>: xxx ' sirule BOL' */
			/* eol <offset>: xxx ' sirule EOL' */
			n = sscanf(cmdp, "%col %u: %s",
				   &c, &ofline, op);
			Errx(n != 3, "n %d, %s", n, cmdp);
			memset(src.p + ofline, NOP, xxx_len(ofline, NULL));
		} else {
			/* <offset>: eop  h=0 v=2206 */
			n = sscanf(cmdp, "%u: eop  h=%d v=%d",
				   &ofeop, &page.h, &page.v);
			Errx(n != 3, "n %d, %s", n, cmdp);

			Dpri("last %u\n", last);
			ssz = write(dst.fd, src.p + last, ofeop - last);
			Errx(ssz != ofeop - last, "write, %p, %u, %u",
			     src.p, last, ofeop);
			last = ofeop;
			Dpri("last %u, 0x%x\n", last, last);
			page_write(dst.fd, &page);
			ssz = write(dst.fd, src.p + last, 1);
			Err(ssz != 1, "write");
			last++;
			page_reinit(&page);
		}
	}

	postamble(last, ofbop, st.st_size);

	return 0;
}
