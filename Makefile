
Dir ?= /tmp/dsr
export Dir
# latex -output-directory requires an existing dir
$(shell mkdir -p ${Dir})

# TDS layout
InstallBase ?= ${Dir}/texmf-dist
InstallSty ?= ${InstallBase}/tex/latex/dvisirule
InstallScript ?= ${InstallBase}/scripts/dvisirule
InstallBin ?= ${InstallBase}/bin
export InstallSty InstallScript InstallBin

include cmd.mk
Lo = '\def\Dir{'${Dir}'}'

########################################

Name = dvisirule
Pdf = ${Dir}/${Name}.pdf
Runtime = $(addprefix ${Dir}/, ${Name}.sty ${Name}.lua)
Tgt = ${Pdf} ${Runtime}
Dtx = ${Name}.dtx

HelpTxt = ${Dir}/help.txt
Fig = demo
FigPdf = $(addprefix ${Dir}/, $(addsuffix .pdf, ${Fig}))
FigTex = $(addprefix ${Dir}/, $(addsuffix print.tex, ${Fig}))

-include privar.mk

########################################

all: ${Tgt}
.PHONY: all clean install

clean:
	${RM} *~ ${Tgt} ${HelpTxt} ${FigPdf} ${FigTex}

# on Windows, see the section "Compile & Install" in dvisirule.pdf
install: ${Runtime}
	install -m 444 -pD ${Dir}/${Name}.sty \
		${InstallSty}/${Name}.sty
	install -m 555 -pD ${Dir}/${Name}.lua \
		${InstallScript}/${Name}.lua
	install -d ${InstallBin}
	ln -sfr ${InstallScript}/${Name}.lua ${InstallBin}/${Name}

.PHONY: test
test: d = $(abspath ${Dir})
test: ${Runtime}
	cd tests && STYDIR=${d} ./run.sh -c ${d}/${Name}.lua -e expected
	cd tests && STYDIR=${d} ./cli.sh ${d}/${Name}.lua

########################################

sty: ${Dir}/${Name}.sty
${Dir}/${Name}.sty: ${Name}.ins ${Dtx}
	$(call Latex, $<)
	ls -l $@

define MakePdf
	$(call Latex, ${1}.dtx)
	$(call Latex, ${1}.dtx)
	cd ${Dir}; \
	${DVIPDFMX} -o ${2} ${1}.dvi
endef

${Dir}/${Name}.pdf: %.pdf: %.sty ${HelpTxt} ${FigPdf} ${FigTex}
	$(call MakePdf,${Name},$@)
	ls -l $@

${FigPdf}: bname = $(notdir $(basename $@))
${FigPdf}: ${Dir}/%.pdf: ${CURDIR}/%.tex ${Runtime}
	$(call Latex, $<)
	cd ${Dir}; \
	texlua ${Dir}/${Name}.lua ${bname}.dvi ${bname}-si.dvi && \
	${DVIPDFMX} ${bname}-si.dvi && \
	${PDFCROP} ${bname}-si.pdf $@
	ebb -O $@ > ${Dir}/${bname}.bb

${FigTex}: demo.tex
	sed -n -e '/definecolor/,/hskip0pt/p' $< |\
	egrep -v '(hfill|hskip)' > $@

${HelpTxt}: ${Dir}/${Name}.lua
	texlua $< -h > $@

${Dir}/${Name}.lua: ${Name}.lua
	install -m 555 -pD $< $@

-include priv.mk
