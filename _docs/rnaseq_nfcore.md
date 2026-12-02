# RNA-seq: `nfcore_rnaseq` and `rnaseq_deseq2`

The lab's standard bulk RNA-seq route since 2026-11-27:

1. `make nfcore_rnaseq`: nf-core/rnaseq **3.28.0** with its default route (Trim Galore, then STAR,
   then Salmon on the STAR alignments: `--aligner star_salmon`), run from the usual project
   layout (`samples.yaml`, `sample.fastq.yaml`, `project_config.yaml`).
2. `make rnaseq_deseq2`: the lab's differential-expression test on the Salmon counts
   (tximport, DESeq2 Wald test, BH, DEG = padj < 0.05 and |FC| > 1.5, apeglm, fgsea over MSigDB Hallmark).
   One lab change to DESeq2's default: see "Changes to DESeq2 defaults" below.

The skill `riazlab_skills/rnaseq-nfcore` tells a coding agent how to set up and run both targets.

## Why this route

Decided by Isaac on 2026-11-27, from a comparison on 10 mouse 4T1 tumours (IGO 18879,
`brca1_sting_rnaseq_Sonali`, deck `lab_rnaseq_pipelines_compared_2026-11-27`). The same reads
went through each pipeline, and the same DESeq2 test was applied to each pipeline's counts. Results
are measured against the reported Salmon result (320 DEGs).

| Pipeline | Reported DEGs kept | Pearson r of log2 FC | IFN-α NES |
|---|---|---|---|
| nf-core/rnaseq 3.28.0 | 286 of 320 (89%) | 0.96 | −2.11 |
| jrflab-modules `make star` (STAR GeneCounts, no trimming) | 244 (76%) | 0.94 | −1.93 |
| old reference RNA-seq scripts (mm10, summarizeOverlaps) | 144 (45%) | 0.82 | −1.87 |

The interferon result held in every pipeline. The gene list depends on the pipeline. Adapter
trimming lets STAR keep 9–17 more percentage points of the pairs. Without it, STAR rejects
those pairs as too short. Caveat: nf-core/rnaseq counts with Salmon, so part of its agreement with
Salmon alone comes from the method. A test with known fold changes (simulated reads) has not been run.

`make star` remains for fusion work (chimeric junctions). It is not the gene-count route.

## Where it runs

| Cluster | Status | Settings |
|---|---|---|
| iris (Slurm + Apptainer) | tested 2026-12-01 (module) and 2026-11-27 (pilot) | `cluster_engine: SLURM` → `SITE = msk_iris` |
| lilac (LSF) | **not tested**: `rnaseq/nfcore/conf/lilac.config` stops the run with an explicit error | compute-node internet, Singularity and CentOS 7 glibc unchecked |

Shared installation on iris (one per cluster; paths in `rnaseq/rnaseq_site.inc`):

| What | Path |
|---|---|
| Nextflow 25.10.4 + Java 17 (pixi; `rnaseq/envs/nextflow/pixi.toml` + `pixi.lock`) | `/data1/riazn/lib/envs/nfcore_rnaseq_nextflow/` |
| R 4.4, DESeq2 1.46.0, tximport 1.34.0, apeglm 1.28.0, fgsea 1.32.2, msigdbr 26.1.1 (`rnaseq/envs/rnaseq_r/pixi.toml`) | `/data1/riazn/lib/envs/rnaseq_de_r/` |
| Container images (28 images, 7.4 GB) | `/data1/riazn/lib/containers/nfcore_rnaseq/` |
| Nextflow home (pipeline code, plugins), per user | `/data1/riazn/lib/nextflow/nxf_home_<user>/` |
| GRCm39 + GENCODE vM39 | `/data1/riazn/data/genome_reference/gencode_mouse_vM39_GRCm39/` |
| STAR + Salmon indexes, transcript FASTA built by nf-core/rnaseq 3.28.0 (default for `ref: GRCm39`; saves about 1 h per project) | `.../gencode_mouse_vM39_GRCm39/nfcore_rnaseq_3.28.0/` |

To install an env again (e.g. on a new cluster), copy the folder with its `pixi.toml` (and the
`pixi.lock` for Nextflow), then run `pixi install` in it. Before that, write `.pixi/config.toml` with
`detached-environments = false` in the same folder. **Known pitfall:** a user-global pixi config with
`detached-environments = "/tmp/..."` puts the env on the login node's `/tmp`, which compute nodes
cannot see.

For the R env, also run `pixi run install-genomeinfodbdata` once after `pixi install`. pixi skips the post-link scripts of
Bioconductor data packages, so without this DESeq2 stops with `there is no package called 'GenomeInfoDbData'`
(seen 2026-12-01 on iris; the same fix was needed in the rock project env).

The jrflab conda env (`jrflab-modules-0.1.4`) does not exist on iris. These two targets do not need
it: their jobs activate `rnaseq/nfcore/runtime` and `rnaseq/envs/rnaseq_r/runtime`, and on iris
`run.py` runs under `/usr/bin/python3` (`RUN_PYTHON`, `config.inc`). The other targets of the modules
have not been run under Slurm on iris.

## Project set-up

```
<project>/
  Makefile              include modules/Makefile        (perl modules/init_project)
  modules/              clone of ipstone/modules
  project_config.yaml   see _docs/examples/rnaseq_nfcore_mouse/
  samples.yaml          one entry per sample: - name: S1 / tumor: [S1]
  sample.fastq.yaml     S1: [[R1.fastq.gz, R2.fastq.gz], ...]   one pair per lane
  rnaseq_design.tsv     sample<TAB>group[<TAB>covariates]       for rnaseq_deseq2
```

Then `python3 modules/scripts/configure.py` (iris) writes `project_config.inc`.

Sample names: no underscores (the modules' rule). Lanes of one sample are listed as several pairs.
nf-core/rnaseq merges them.

### Keys (`project_config.yaml`, written to `project_config.inc` in upper case)

| Key | Default | Meaning |
|---|---|---|
| `cluster_engine` | — | `SLURM` on iris |
| `cluster_queue`, `cluster_extra_args` | — | `cpu`, `--account=riazn` on iris |
| `ref` | b37 | `GRCm39` (mouse, RNA-seq only); human: see below |
| `seq_type` | — | `RNASEQ` |
| `nfcore_rnaseq_version` | 3.28.0 | nf-core release; change only by a lab decision |
| `nfcore_rnaseq_index_args` | GRCm39 on iris: the shared 3.28.0 indexes; otherwise `--save_reference` | e.g. `--star_index <dir> --salmon_index <dir> --transcript_fasta <fa>` to reuse indexes |
| `nfcore_rnaseq_head_in_driver` | true | the Nextflow head runs in the driver job; `false`: separate job |
| `rnaseq_num_attempts` | 1 | make attempts for the two RNA-seq targets |
| `nfcore_rnaseq_strandedness` | auto | Salmon infers it; the acceptance check requires one library type for all samples |
| `nfcore_rnaseq_extra_args` | — | any other nf-core/rnaseq parameter |
| `nfcore_rnaseq_fasta`, `nfcore_rnaseq_gtf`, `nfcore_rnaseq_gencode` | from the genome include | human or other genomes |
| `rnaseq_contrast` | — (required) | `<variable>,<test>,<reference>`, e.g. `group,BrSt,Br` |
| `rnaseq_design_file` | rnaseq_design.tsv | sample sheet for DE |
| `rnaseq_design_formula` | `~ <variable>` | e.g. `~ batch + group` |
| `rnaseq_deg_padj`, `rnaseq_deg_fc`, `rnaseq_min_count` | 0.05, 1.5, 10 | lab DEG rule and prefilter |
| `rnaseq_gene_sets` | MSigDB Hallmark | a `.gmt` of pre-specified sets instead |

**Human:** no human GENCODE reference is installed for nf-core yet. Download one first,
e.g. GENCODE GRCh38 primary assembly and GTF, with md5 check and a README. Then set
`nfcore_rnaseq_fasta`, `nfcore_rnaseq_gtf` and `nfcore_rnaseq_gencode: true`, and keep `ref: b37` or `hg38`.

## Run

Run make inside a Slurm job, not on the login node: make submits the jobs and waits for them, and
it stops submitting if the login node restarts. Use the driver script of the skill
(`riazlab_skills/rnaseq-nfcore/templates/run_make_driver.sbatch`: 2 cores, 12 GB, 7 days):

```bash
sbatch -J make_nfcore_rnaseq run_make_driver.sbatch nfcore_rnaseq
# then, with rnaseq_design.tsv written:
sbatch -J make_rnaseq_deseq2 run_make_driver.sbatch rnaseq_deseq2
```

How the jobs are layered on iris:

```
sbatch run_make_driver.sbatch nfcore_rnaseq     1 Slurm job: make + qmake.pl + the Nextflow head process
 └ Nextflow (conf/iris.config, executor slurm)   one Slurm job per pipeline step, at most 20 at a time
make rnaseq_deseq2                               run.py -> SlurmBackend -> sbatch --wait (1 job, R)
```

`make nfcore_rnaseq` runs these steps in order:
1. `nfcore_rnaseq/samplesheet.csv` from `sample.fastq.yaml` (stops if a FASTQ is missing).
2. `nfcore_rnaseq/nextflow_command.sh`: the exact command, kept as the record of the run.
3. The Nextflow head process runs inside the driver job. Its log is `log/nfcore_rnaseq.<date>/nextflow_head.log`.
   Nextflow submits each step as its own Slurm job (at most 20 at a time). `-resume` is always on,
   so running the target again continues from `nfcore_rnaseq/work/`.
   - On a login node the rule stops with an explicit error (no `SLURM_JOB_ID`).
   - `nfcore_rnaseq_head_in_driver: false` submits the head as a separate job instead (2 cores, 7 days).
4. `nfcore_rnaseq/acceptance_checks.tsv`. The target is complete only if every check passes:
   - every sample has a non-empty `quant.sf`;
   - STAR input pairs equal the pairs Trim Galore kept, so no reads were lost between the steps;
   - one library type for all samples;
   - the release in `software_versions` is the requested one;
   - the params JSON and the execution trace exist.

Cost on iris (pilot, 10 samples of 34–61 M pairs, index built): about 3 h, 55 CPU hours;
`work/` 567 GB, `results/` 98 GB (51 GB of it the genome and index, kept by `--save_reference`).
After the acceptance checks pass and the outputs are copied, `work/` can be deleted, but then `-resume` is no longer possible.

### Failures and notices

- **Nextflow:** nf-core retries a step once with more memory or time when it fails with a resource
  exit code. Any other failure stops the run. The last lines of the head log are copied into make's
  log.
- **make:** one attempt for `nfcore_rnaseq` and `rnaseq_deseq2` (`RNASEQ_NUM_ATTEMPTS`, default 1;
  the other targets keep 10). A deterministic error is not repeated: on 2026-12-01 a missing R
  package failed 9 identical attempts before this change.
- **Acceptance checks:** they catch a run that completed without error but is wrong.
- **Slack:** `qmake.pl` posts the start, finish or failure of each target with `curl` to the webhooks
  in `SLACK_URL_FIN` (finished) and `SLACK_URL_ERR` (failed).
  - The URLs are credentials. Keep them in a private file outside every git repo:
    `~/.config/riazlab/pipeline_slack.env`, mode 600, with lines `export SLACK_URL_ERR=...`,
    `export SLACK_URL_FIN=...` and `export SLACK_URL_QC=...`.
  - The driver script loads that file. On iris, `~/.ipdot/.shell_secrets`, which git ignores, also
    loads it for interactive shells.
  - Without the file, no notice is sent and the driver log says "Slack notices: off".
  - iris compute nodes reach `hooks.slack.com` (checked 2026-12-01).
  - nf-core's own `--hook_url` is **not** used: nf-core writes every parameter to
    `results/pipeline_info/params_*.json`, so the webhook would end up in each project's results.
- **Email:** the mail calls in `qmake.pl` are commented out, so none is sent.

## Outputs to use

| File | What |
|---|---|
| `nfcore_rnaseq/results/star_salmon/<sample>/quant.sf` | Salmon transcript estimates (input of `rnaseq_deseq2`) |
| `nfcore_rnaseq/results/star_salmon/salmon.merged.tx2gene.tsv` | transcript → gene ID and symbol |
| `nfcore_rnaseq/results/star_salmon/<sample>.markdup.sorted.bam` | STAR genome alignments |
| `nfcore_rnaseq/results/multiqc/star_salmon/multiqc_report.html` | QC report |
| `nfcore_rnaseq/results/pipeline_info/` | software versions, params, trace |
| `nfcore_rnaseq/acceptance_checks.tsv` | per-sample reads, mapping and library type, and the checks |
| `rnaseq_deseq2/de_all_genes.tsv.gz`, `deg_up.tsv`, `deg_down.tsv` | DE results (MLE and apeglm log2 FC) |
| `rnaseq_deseq2/fgsea_hallmark.tsv` | GSEA, BH over the 50 Hallmark sets |
| `rnaseq_deseq2/counts_ledger.tsv`, `run_parameters.tsv`, `sessionInfo.txt` | record of the run |

Hazard to watch for: Salmon's `percent_mapped` in nf-core output (97–98%) is a share of the STAR
transcriptome alignments, not of the read pairs. Report mapping from `acceptance_checks.tsv`
(STAR unique % of the trimmed pairs).

## Changes to DESeq2 defaults

`rnaseq_deseq2` departs from the DESeq2 vignette in one place. The change applies only to the
apeglm-shrunken log2 FC.

**apeglm is run on the outlier-replaced counts (added 2026-12-02, Isaac's decision).**

- **The problem in DESeq2:**
  - In any group with 7 or more samples, `DESeq()` replaces single-sample outlier counts (Cook's
    distance; `minReplicatesForReplace = 7`).
  - It fits the dispersions and the Wald test on the replaced counts, but `counts(dds)` still returns
    the original counts. The replaced counts are in `assays(dds)[["replaceCounts"]]`.
  - `lfcShrink(type = "apeglm")` reads `counts(dds)`. A gene with an outlier can therefore get a
    shrunken log2 FC whose sign is opposite to its Wald statistic and padj.
  - Checked in the installed code, DESeq2 1.46.0.
- **Source of the report:** a post by B. Kamholtz on X (2026), citing DESeq2 GitHub issue #136
  (1 October 2026). DESeq2's maintainers treated it as intended behaviour and added a documentation note.
  We checked only the mechanism, not the post's other claims (TCGA cohorts, published papers).
- **Reproduced here:** `rnaseq/scripts/tests/deseq2_lfcshrink_outlier_check.R`, run 2026-12-02.
  - Simulation: 8 v 8 samples and 3,000 genes; one sample spiked in 100 genes.
  - Of 1,809 genes with padj < 0.05, 61 had an apeglm log2 FC of opposite sign to the Wald statistic.
  - The unshrunken (MLE) log2 FC had the opposite sign in 0 genes.
- **Lab fix:** when `replaceCounts` exists, the script runs `lfcShrink` on a copy of the data whose
  counts are the replaced counts, the same counts the Wald test used.
  - In the simulation: 0 sign disagreements of 1,809.
  - When DESeq2 replaced nothing (all groups under 7 samples), the object is unchanged, so results
    are identical to before.
  - Alternative not chosen: `minReplicatesForReplace = Inf`, no replacement. It also gave 0
    disagreements, but the 100 outlier genes lost their padj (1,745 significant genes, not 1,809).
- **What it affects:**
  - Affected: the `log2FC_shrunk` column and the fgsea ranking, which uses the shrunken log2 FC.
  - Never affected: the DEG lists, up/down calls, padj and the volcano plot, which use the MLE log2 FC.
- **Record in each run:**
  - `counts_ledger.tsv`: `genes_with_replaced_outlier_count` and `padj_genes_shrunk_sign_opposite_to_stat`.
    The second should be 0; the script warns if it is not.
  - `run_parameters.tsv`: `apeglm_counts` (original or replaced).
- **Older results:** results made before 2026-12-02 with any group of 7 or more samples, in this module or
  with the vignette code anywhere, may have wrong-sign shrunken log2 FC and GSEA ranks. Rerun them.
  The IGO 18879 pilot (5 v 5) was not affected.

## Verification record

- `rnaseq_deseq2` script, 2026-12-01: applied to the 10-tumour pilot outputs it reproduces the lab's
  comparison exactly. 26,775 genes pass the prefilter and 20,310 are tested; DEGs are 215 up and 171 down.
  log2 FC and padj are identical for every gene. With the project's 11 pre-specified sets, IFN-α gives NES −2.107
  and padj 1.5e−07.
- `nfcore_rnaseq` target, 2026-12-01: the nf-core test profile through the module's runtime and
  iris config, and 2 tumours of IGO 18879 (Br156, BrSt166) through `make nfcore_rnaseq` with the
  pilot's indexes. The 2 tumours' Salmon counts (all 481,956 transcripts) and STAR mapping numbers
  are identical to the pilot. Detail: `rnaseq/nfcore/TEST_RECORD.md`.
