# nf-core/rnaseq, pinned release, run from the jrflab-modules project layout.
#
# make nfcore_rnaseq
#   sample.fastq.yaml + SAMPLES -> nfcore_rnaseq/samplesheet.csv
#   -> one cluster job runs the Nextflow head process (nfcore_rnaseq/nextflow_command.sh); Nextflow
#      submits each pipeline step as its own job through the site config (rnaseq/nfcore/conf/)
#   -> nfcore_rnaseq/acceptance_checks.tsv (rnaseq/nfcore/check_nfcore_rnaseq.py); the target is
#      complete only if every check passes.
# Lab standard since 2026-11-27 (decision on the IGO 18879 pilot): nf-core/rnaseq 3.28.0 with its default
# route Trim Galore -> STAR -> Salmon (--aligner star_salmon). Gene-level DE: make rnaseq_deseq2.
# Documentation: modules/_docs/rnaseq_nfcore.md. Tested on iris (Slurm + Apptainer) only.

include modules/Makefile.inc
include modules/rnaseq/rnaseq_site.inc

LOGDIR ?= log/nfcore_rnaseq.$(NOW)

NFCORE_RNASEQ_VERSION ?= 3.28.0
NFCORE_RNASEQ_DIR ?= nfcore_rnaseq
NFCORE_RNASEQ_ALIGNER ?= star_salmon
# auto: Salmon infers the library type per sample; the acceptance check requires one type for all
NFCORE_RNASEQ_STRANDEDNESS ?= auto
NFCORE_RNASEQ_PROFILE ?= singularity
NFCORE_RNASEQ_FASTA ?= $(RNASEQ_FASTA)
NFCORE_RNASEQ_GTF ?= $(RNASEQ_GTF)
NFCORE_RNASEQ_GENCODE ?= $(RNASEQ_GTF_IS_GENCODE)
# prebuilt indexes, e.g. --star_index <dir> --salmon_index <dir>; empty: nf-core builds them
# (--save_reference keeps them under results/genome/ for the next project)
# default: the shared indexes of the genome include, if they were built by this release
# (GRCm39.inc: RNASEQ_NFCORE_INDEX_ARGS, RNASEQ_NFCORE_INDEX_VERSION); otherwise nf-core builds and saves them
NFCORE_RNASEQ_INDEX_ARGS ?= $(if $(and $(RNASEQ_NFCORE_INDEX_ARGS),$(filter $(NFCORE_RNASEQ_VERSION),$(RNASEQ_NFCORE_INDEX_VERSION))),$(RNASEQ_NFCORE_INDEX_ARGS),--save_reference)
# any other nf-core/rnaseq parameter, e.g. --skip_qualimap
NFCORE_RNASEQ_EXTRA_ARGS ?=
NFCORE_RNASEQ_WORKDIR ?= $(CURDIR)/$(NFCORE_RNASEQ_DIR)/work
# the head process is light; the pipeline steps get their own jobs. -m is per core; -w in minutes (7 days)
NFCORE_RNASEQ_HEAD_IN_DRIVER ?= true
# used only with NFCORE_RNASEQ_HEAD_IN_DRIVER=false
NFCORE_RNASEQ_HEAD_RESOURCES ?= -n 2 -s 6G -m 6G -w 10080
NFCORE_RNASEQ_RUNTIME = $(CURDIR)/modules/rnaseq/nfcore/runtime
SAMPLE_FASTQ_FILE ?= sample.fastq.yaml
# read by rnaseq/nfcore/runtime/bin/activate inside the head job
export NFCORE_RNASEQ_NEXTFLOW_ENV NFCORE_RNASEQ_NXF_HOME NFCORE_RNASEQ_SINGULARITY_CACHE NFCORE_RNASEQ_WORKDIR NFCORE_RNASEQ_NXF_OPTS

$(if $(NFCORE_RNASEQ_FASTA),,$(error nfcore_rnaseq: no genome FASTA. Set ref: GRCm39 (mouse) in project_config.yaml, or NFCORE_RNASEQ_FASTA and NFCORE_RNASEQ_GTF in project_config.inc; see modules/_docs/rnaseq_nfcore.md))
$(if $(NFCORE_RNASEQ_GTF),,$(error nfcore_rnaseq: no GTF. Set NFCORE_RNASEQ_GTF in project_config.inc))
$(if $(SAMPLES),,$(error nfcore_rnaseq: SAMPLES is empty; check samples.yaml and project_config.inc))

# local steps: no jrflab conda env (it does not exist on iris)
NF_INIT = umask $(UMASK); mkdir -p $(@D); set -o pipefail;

PHONY += nfcore_rnaseq
nfcore_rnaseq : $(NFCORE_RNASEQ_DIR)/acceptance_checks.tsv

$(NFCORE_RNASEQ_DIR)/samplesheet.csv : $(SAMPLE_FASTQ_FILE)
	$(NF_INIT) $(NFCORE_RNASEQ_PYTHON) modules/rnaseq/nfcore/write_samplesheet.py \
		--fastq_yaml $< --samples "$(SAMPLES)" --strandedness $(NFCORE_RNASEQ_STRANDEDNESS) --out $@

# The exact command is written to a file first, so each run keeps a record of what was run.
# -resume is always on: re-running the target continues from the cached steps in work/.
$(NFCORE_RNASEQ_DIR)/nextflow_command.sh : $(NFCORE_RNASEQ_DIR)/samplesheet.csv
	$(NF_INIT) { \
	echo '#!/usr/bin/env bash'; \
	echo '# written by modules/rnaseq/nfcoreRnaseq.mk on $(NOW); run from $(CURDIR)/$(NFCORE_RNASEQ_DIR)'; \
	echo 'set -euo pipefail'; \
	echo 'cd $(CURDIR)/$(NFCORE_RNASEQ_DIR)'; \
	echo 'nextflow -version | grep -i version'; \
	echo 'nextflow run nf-core/rnaseq -r $(NFCORE_RNASEQ_VERSION) -profile $(NFCORE_RNASEQ_PROFILE) -c $(NFCORE_RNASEQ_SITE_CONFIG) \'; \
	echo '    --input samplesheet.csv --outdir results --aligner $(NFCORE_RNASEQ_ALIGNER) \'; \
	echo '    --fasta $(NFCORE_RNASEQ_FASTA) --gtf $(NFCORE_RNASEQ_GTF) $(if $(findstring true,$(NFCORE_RNASEQ_GENCODE)),--gencode) \'; \
	echo '    $(NFCORE_RNASEQ_INDEX_ARGS) $(NFCORE_RNASEQ_EXTRA_ARGS) -work-dir $(NFCORE_RNASEQ_WORKDIR) -resume'; \
	} > $@.tmp && chmod +x $@.tmp && mv $@.tmp $@

# The Nextflow head process is light, and make already runs inside a Slurm job (the driver), so by
# default it runs in that job (no second waiting job). It must not run on a login node: with
# USE_CLUSTER=true the rule stops unless it is inside a Slurm or LSF job.
# NFCORE_RNASEQ_HEAD_IN_DRIVER=false submits the head process as its own job instead (run.py).
ifeq ($(NFCORE_RNASEQ_HEAD_IN_DRIVER),true)
$(NFCORE_RNASEQ_DIR)/results/pipeline_info/nfcore_rnaseq.done : $(NFCORE_RNASEQ_DIR)/nextflow_command.sh
	$(NF_INIT) if [ "$(USE_CLUSTER)" = true ] && [ -z "$${SLURM_JOB_ID:-}$${LSB_JOBID:-}" ]; then \
		echo "nfcore_rnaseq: run make inside a cluster job (sbatch run_make_driver.sbatch nfcore_rnaseq), not on a login node; see modules/_docs/rnaseq_nfcore.md" >&2; exit 1; fi; \
	mkdir -p $(LOGDIR); source $(NFCORE_RNASEQ_RUNTIME)/bin/activate && \
	bash $< > $(LOGDIR)/nextflow_head.log 2>&1 && date > $@ || \
	{ echo "nfcore_rnaseq: Nextflow stopped; last lines of $(LOGDIR)/nextflow_head.log:" >&2; tail -20 $(LOGDIR)/nextflow_head.log >&2; exit 1; }
else
$(NFCORE_RNASEQ_DIR)/results/pipeline_info/nfcore_rnaseq.done : $(NFCORE_RNASEQ_DIR)/nextflow_command.sh
	$(call RUN,$(NFCORE_RNASEQ_HEAD_RESOURCES) -v $(NFCORE_RNASEQ_RUNTIME),"bash $< && date > $@")
endif

$(NFCORE_RNASEQ_DIR)/acceptance_checks.tsv : $(NFCORE_RNASEQ_DIR)/results/pipeline_info/nfcore_rnaseq.done
	$(NF_INIT) $(NFCORE_RNASEQ_PYTHON) modules/rnaseq/nfcore/check_nfcore_rnaseq.py \
		--results $(NFCORE_RNASEQ_DIR)/results --samples "$(SAMPLES)" --version $(NFCORE_RNASEQ_VERSION) --out $@

.PHONY: $(PHONY)
.DELETE_ON_ERROR:
