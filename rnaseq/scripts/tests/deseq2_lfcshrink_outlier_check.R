#!/usr/bin/env Rscript
# Check for the DESeq2 lfcShrink / outlier-replacement sign problem and for the lab fix in
# rnaseq/scripts/rnaseq_deseq2.R (documented in _docs/rnaseq_nfcore.md, "Changes to DESeq2 defaults").
#
# Simulation: 3,000 genes, 8 v 8 samples (DESeq2 replaces outliers in groups of >= 7). In 100 genes one
# sample of the lower group gets a large spike, against the true direction. Three ways to shrink:
#   default   lfcShrink(apeglm) on dds as returned by DESeq()     (reads the original, spiked counts)
#   lab fix   lfcShrink(apeglm) on a copy with the replaced counts (what rnaseq_deseq2.R does)
#   no repl.  DESeq(minReplicatesForReplace = Inf)                 (no replacement; outlier genes lose padj)
# Reports, among genes with padj < 0.05, how many have an apeglm log2 FC of opposite sign to the Wald
# statistic. Exit status 1 if the lab fix leaves any such gene.
#
# usage: Rscript deseq2_lfcshrink_outlier_check.R [dds.rds]   (optional: report replacement in a real run)
# Run with the lab R env: /data1/riazn/lib/envs/rnaseq_de_r/.pixi/envs/default/bin/Rscript
# Result 2026-12-02 (DESeq2 1.46.0, apeglm 1.28.0): default 61 of 1,809; lab fix 0; no repl. 0 of 1,745.
suppressMessages({library(DESeq2); library(apeglm)})
cat("DESeq2", as.character(packageVersion("DESeq2")), "apeglm", as.character(packageVersion("apeglm")), "\n")

a <- commandArgs(TRUE)
if (length(a) >= 1) {
  dds <- readRDS(a[1])
  cat("run:", a[1], "\n"); print(table(colData(dds)[[all.vars(design(dds))[length(all.vars(design(dds)))]]]))
  cat("replaceCounts assay present:", "replaceCounts" %in% assayNames(dds),
      "; genes with a replaced count:", if (!is.null(mcols(dds)$replace)) sum(mcols(dds)$replace, na.rm = TRUE) else 0, "\n\n")
}

set.seed(1)
sim <- makeExampleDESeqDataSet(n = 3000, m = 16, betaSD = 1.5, interceptMean = 6)
cts <- counts(sim); g <- colData(sim)$condition
spk <- 1:100
for (i in spk) {
  lo <- if (mean(cts[i, g == "A"]) < mean(cts[i, g == "B"])) "A" else "B"
  j <- which(g == lo)[1]; cts[i, j] <- as.integer(min(max(cts[i, ]) * 30, 1e8))
}
storage.mode(cts) <- "integer"; counts(sim) <- cts
coef <- "condition_B_vs_A"
n_flip <- function(shr, res) { s <- which(!is.na(res$padj) & res$padj < 0.05)
  c(padj = length(s), opposite = sum(sign(shr$log2FoldChange[s]) != sign(res$stat[s]))) }

sim <- DESeq(sim, quiet = TRUE)
res <- results(sim, name = coef)
cat("genes with a replaced count:", sum(mcols(sim)$replace, na.rm = TRUE), "\n")
d <- n_flip(lfcShrink(sim, coef = coef, type = "apeglm", quiet = TRUE), res)
fx <- sim; counts(fx) <- assays(sim)[["replaceCounts"]]
f <- n_flip(lfcShrink(fx, coef = coef, type = "apeglm", quiet = TRUE), res)
nr <- DESeq(sim, minReplicatesForReplace = Inf, quiet = TRUE); r3 <- results(nr, name = coef)
n <- n_flip(lfcShrink(nr, coef = coef, type = "apeglm", quiet = TRUE), r3)
cat(sprintf("default : %d of %d padj<0.05 genes with apeglm sign opposite to the Wald stat\n", d["opposite"], d["padj"]))
cat(sprintf("lab fix : %d of %d\n", f["opposite"], f["padj"]))
cat(sprintf("no repl.: %d of %d (spiked genes without padj: %d of %d)\n", n["opposite"], n["padj"], sum(is.na(r3$padj[spk])), length(spk)))
if (f["opposite"] > 0) { cat("FAIL: the lab fix leaves sign disagreements\n"); quit(status = 1) }
cat("PASS\n")
