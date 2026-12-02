# vim: set ft=make :
# Site paths for the RNA-seq targets nfcore_rnaseq and rnaseq_deseq2 (rnaseq/nfcoreRnaseq.mk,
# rnaseq/rnaseqDeseq2.mk). All ?= defaults: override any one in project_config.inc or config.inc.
# Shared environments and caches are installed once per cluster (modules/_docs/rnaseq_nfcore.md).
ifndef RNASEQ_SITE_INC
RNASEQ_SITE_INC = true

ifeq ($(SITE),msk_iris)
NFCORE_RNASEQ_SITE_CONFIG ?= $(CURDIR)/modules/rnaseq/nfcore/conf/iris.config
NFCORE_RNASEQ_NEXTFLOW_ENV ?= /data1/riazn/lib/envs/nfcore_rnaseq_nextflow/.pixi/envs/default
NFCORE_RNASEQ_NXF_HOME ?= /data1/riazn/lib/nextflow/nxf_home_$(USER)
NFCORE_RNASEQ_SINGULARITY_CACHE ?= /data1/riazn/lib/containers/nfcore_rnaseq
RNASEQ_R_ENV ?= /data1/riazn/lib/envs/rnaseq_de_r/.pixi/envs/default
NFCORE_RNASEQ_PYTHON ?= /usr/bin/python3
else
# lilac (LSF): not tested with nf-core; lilac.config stops the run with an explicit error
NFCORE_RNASEQ_SITE_CONFIG ?= $(CURDIR)/modules/rnaseq/nfcore/conf/lilac.config
NFCORE_RNASEQ_NEXTFLOW_ENV ?= /data/riazlab/lib/envs/nfcore_rnaseq_nextflow/.pixi/envs/default
NFCORE_RNASEQ_NXF_HOME ?= $(HOME)/share/data/$(USER)/nextflow_home
NFCORE_RNASEQ_SINGULARITY_CACHE ?= /data/riazlab/lib/containers/nfcore_rnaseq
RNASEQ_R_ENV ?= /data/riazlab/lib/envs/rnaseq_de_r/.pixi/envs/default
NFCORE_RNASEQ_PYTHON ?= python
endif

endif
