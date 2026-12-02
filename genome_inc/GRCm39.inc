# vim: set ft=make:
ifndef GRCM39_INC
# Mouse GRCm39 with GENCODE vM39 annotation, for RNA-seq only (targets nfcore_rnaseq and
# rnaseq_deseq2). The DNA targets (alignment with bwamem, variant callers, FACETS, SV callers)
# have no GRCm39 resources: use REF = GRCm38 for mouse DNA. Files downloaded 2026-11-17 from
# GENCODE release M39 (md5 checked; README.txt beside them). Paths checked 2026-12-01.
REF = GRCm39
SPECIES = mouse
REF_NAME := GRCm39

ifeq ($(SITE),msk_iris)
RNASEQ_REF_DIR ?= /data1/riazn/data/genome_reference/gencode_mouse_vM39_GRCm39
else
RNASEQ_REF_DIR ?= /data/riazlab/lib/reference/gencode_mouse_vM39_GRCm39
endif
RNASEQ_FASTA ?= $(RNASEQ_REF_DIR)/GRCm39.primary_assembly.genome.fa.gz
RNASEQ_GTF ?= $(RNASEQ_REF_DIR)/gencode.vM39.primary_assembly.annotation.gtf.gz
# GENCODE GTF: nf-core/rnaseq needs --gencode (transcript IDs in the FASTA headers carry |-fields)
RNASEQ_GTF_IS_GENCODE ?= true
REF_FASTA ?= $(RNASEQ_FASTA)

# STAR and Salmon indexes and the transcript FASTA built by nf-core/rnaseq 3.28.0 (STAR 2.7.11b,
# Salmon 2.11.0) from the files above with --gencode, in the IGO 18879 pilot (2026-11-27); copied to
# the shared reference 2026-12-01 (README.md and MD5SUMS there). Used only when the run's release
# equals RNASEQ_NFCORE_INDEX_VERSION (rnaseq/nfcoreRnaseq.mk). Saves about 1 h per project.
ifeq ($(SITE),msk_iris)
RNASEQ_NFCORE_INDEX_DIR ?= $(RNASEQ_REF_DIR)/nfcore_rnaseq_3.28.0
RNASEQ_NFCORE_INDEX_VERSION ?= 3.28.0
RNASEQ_NFCORE_INDEX_ARGS ?= --star_index $(RNASEQ_NFCORE_INDEX_DIR)/index/star --salmon_index $(RNASEQ_NFCORE_INDEX_DIR)/index/salmon --transcript_fasta $(RNASEQ_NFCORE_INDEX_DIR)/genome.transcripts.fa
endif

endif
GRCM39_INC = true
