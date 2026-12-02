# Lab-standard gene-level differential expression from the nfcore_rnaseq outputs.
#
# make rnaseq_deseq2 RNASEQ_CONTRAST=group,BrSt,Br
#   needs: nfcore_rnaseq/acceptance_checks.tsv (make nfcore_rnaseq) and a design file
#          (RNASEQ_DESIGN_FILE, default rnaseq_design.tsv: tab-separated, columns sample, group, ...)
#   Salmon quant.sf -> tximport -> summed count >= 10 -> DESeq2 Wald (~ group) -> BH over tested genes
#   -> DEG = padj < 0.05 and |FC| > 1.5 -> apeglm log2 FC -> fgsea over MSigDB Hallmark.
# Outputs in rnaseq_deseq2/: de_all_genes.tsv.gz, deg_up.tsv, deg_down.tsv, fgsea_hallmark.tsv,
# gene count tables, dds.rds, volcano.png and pca.png (each with _data.csv), counts_ledger.tsv,
# run_parameters.tsv, sessionInfo.txt. Script: rnaseq/scripts/rnaseq_deseq2.R.
# Verified 2026-12-01: on the IGO 18879 pilot outputs it reproduces the lab's result exactly
# (20,310 genes tested, 215 up / 171 down; per-gene log2 FC and padj identical; IFN-alpha NES -2.107).

include modules/Makefile.inc
include modules/rnaseq/rnaseq_site.inc

LOGDIR ?= log/rnaseq_deseq2.$(NOW)

NFCORE_RNASEQ_DIR ?= nfcore_rnaseq
RNASEQ_DE_DIR ?= rnaseq_deseq2
RNASEQ_DESIGN_FILE ?= rnaseq_design.tsv
# <variable>,<test level>,<reference level>; fold changes are test v reference
RNASEQ_CONTRAST ?=
# empty: ~ <variable>. Covariates go before the variable, e.g. ~ batch + group
RNASEQ_DESIGN_FORMULA ?=
RNASEQ_DEG_PADJ ?= 0.05
RNASEQ_DEG_FC ?= 1.5
RNASEQ_MIN_COUNT ?= 10
# empty: MSigDB Hallmark for SPECIES (msigdbr); or a .gmt file of pre-specified sets
RNASEQ_GENE_SETS ?=
RNASEQ_DE_RESOURCES ?= -n 2 -s 6G -m 8G -w 240
RNASEQ_R_RUNTIME = $(CURDIR)/modules/rnaseq/envs/rnaseq_r/runtime
export RNASEQ_R_ENV

$(if $(RNASEQ_CONTRAST),,$(error rnaseq_deseq2: set RNASEQ_CONTRAST=<variable>,<test level>,<reference level>, e.g. group,BrSt,Br; see modules/_docs/rnaseq_nfcore.md))
$(if $(filter mouse human,$(SPECIES)),,$(if $(RNASEQ_GENE_SETS),,$(error rnaseq_deseq2: SPECIES=$(SPECIES) has no Hallmark default; set RNASEQ_GENE_SETS to a .gmt file)))

PHONY += rnaseq_deseq2
rnaseq_deseq2 : $(RNASEQ_DE_DIR)/de_all_genes.tsv.gz

$(RNASEQ_DE_DIR)/de_all_genes.tsv.gz : $(NFCORE_RNASEQ_DIR)/acceptance_checks.tsv $(RNASEQ_DESIGN_FILE)
	$(call RUN,$(RNASEQ_DE_RESOURCES) -v $(RNASEQ_R_RUNTIME),"Rscript modules/rnaseq/scripts/rnaseq_deseq2.R \
		results=$(NFCORE_RNASEQ_DIR)/results design=$(RNASEQ_DESIGN_FILE) contrast=$(RNASEQ_CONTRAST) \
		$(if $(RNASEQ_DESIGN_FORMULA),'formula=$(RNASEQ_DESIGN_FORMULA)') species=$(SPECIES) \
		padj=$(RNASEQ_DEG_PADJ) fc=$(RNASEQ_DEG_FC) min_count=$(RNASEQ_MIN_COUNT) \
		$(if $(RNASEQ_GENE_SETS),gene_sets=$(RNASEQ_GENE_SETS)) outdir=$(RNASEQ_DE_DIR)")

.PHONY: $(PHONY)
.DELETE_ON_ERROR:
