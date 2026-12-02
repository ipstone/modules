# Test record: `make nfcore_rnaseq` and `make rnaseq_deseq2` (iris, 2026-12-01)

All tests ran on iris (Slurm, account riazn, partition cpu, Apptainer) with nf-core/rnaseq 3.28.0,
Nextflow 25.10.4 and the shared installs listed in `_docs/rnaseq_nfcore.md`. Test folders:
`/data1/riazn/lib/pipelines/modules/setups/`.

Reference result: the IGO 18879 pilot (`/data1/riazn/projects/peix/brca1_sting_rnaseq_Sonali/nfcore_rnaseq/`,
10 mouse 4T1 tumours, run by hand with the same release on 2026-11-27).

| # | Test | Folder | Result |
|---|---|---|---|
| 1 | nf-core `-profile test` through the module's runtime (`rnaseq/nfcore/runtime`) and `conf/iris.config` | `rnaseq_nfcore_2samples/test_profile/` | "Pipeline completed successfully", 5 min 28 s |
| 2 | 2 tumours (Br156, BrSt166) through `make nfcore_rnaseq`, head process as its own job, pilot indexes given explicitly | `rnaseq_nfcore_2samples/` | completed in 2 h 11 min; acceptance checks PASS (library type ISR for both). **Identical to the pilot**: all 481,956 transcripts have the same Salmon NumReads in `quant.sf`; STAR input pairs, uniquely mapped pairs (87.73% and 85.46%) and multi-mapped pairs are the same |
| 3 | `make rnaseq_deseq2` on the 10 pilot tumours (pilot counts linked in) | `rnaseq_deseq2_pilot10/` | 20,310 genes tested; 215 DEGs up, 171 down, as in the pilot. Hallmark IFN-α NES −2.102, padj 7.1e−07 (BH over the 50 Hallmark sets). The script run on rock against the pilot table gives identical log2 FC, padj and DEG calls for all 26,775 prefiltered genes |
| 4 | acceptance check on the pilot outputs; negative test with one quant.sf removed | `rnaseq_deseq2_pilot10/` | PASS for 10 samples; the negative test stopped with an explicit error and wrote no TSV |
| 5 | `nfcore_rnaseq` started by make on a login node (USE_CLUSTER=true, no Slurm job) | – | stopped with the explicit "run make inside a cluster job" error; Nextflow did not start |
| 6 | `conf/lilac.config` | – | stops with "nf-core/rnaseq has not been tested on lilac" (exit 1), as intended |
| 7 | Current code, 2 tumours: driver job `run_make_driver.sbatch` with Slack env, head process inside the driver, one make attempt, shared 3.28.0 indexes by default (no index setting in the project) | `rnaseq_nfcore_2samples_v2/` | completed in 2 h 11 min (driver job, `qmake.pl -r 1`, "Slack notices: on"); no index was built (shared `nfcore_rnaseq_3.28.0/` indexes used); acceptance checks PASS; Salmon counts and STAR numbers identical to the pilot, as in test 2; no webhook in `params_*.json`; the Slack "finished" message was received (confirmed by Isaac, 2026-12-02) |

Shared index copy (`gencode_mouse_vM39_GRCm39/nfcore_rnaseq_3.28.0/`): file list and sizes identical to
the pilot's `results/genome/`; MD5SUMS written for the copy (26 files); the source files match all 26 checksums (`md5sum -c`, job 16104688).

Errors found and corrected during testing:
- GSEA ranking first used only genes with a padj (IFN-α set size 92, not 94); corrected to all genes
  with a Wald statistic. After the correction NES matched the pilot (−2.10698).
- The R env built with pixi had no `GenomeInfoDbData` (pixi skips Bioconductor post-link scripts);
  DESeq2 did not load. Corrected with the `install-genomeinfodbdata` task in `envs/rnaseq_r/pixi.toml`.
  The failure was retried 9 times by qmake, which led to `RNASEQ_NUM_ATTEMPTS ?= 1`.
- iris has no `python` on PATH: `RUN_PYTHON = /usr/bin/python3` for SITE msk_iris.

## 2026-12-02: apeglm on the outlier-replaced counts

The DESeq2 change in `rnaseq/scripts/rnaseq_deseq2.R` is explained in `_docs/rnaseq_nfcore.md`, "Changes to DESeq2 defaults".

- **Simulation** (`rnaseq/scripts/tests/deseq2_lfcshrink_outlier_check.R`; 8 v 8 samples, 3,000 genes, 100 spiked):
  - Genes with padj < 0.05 whose apeglm log2 FC has the opposite sign to the Wald statistic: 61 of 1,809 with DESeq2's default; 0 of 1,809 with the lab fix.
  - Result: PASS.
- **10-tumour pilot rerun with the fixed script** (`make rnaseq_deseq2`, job 16347064, `rnaseq_deseq2_pilot10/`):
  - 0 genes had a replaced count (5 v 5).
  - `de_all_genes.tsv.gz`, `deg_up.tsv`, `deg_down.tsv` and `fgsea_hallmark.tsv` are byte-identical to the run before the fix.
