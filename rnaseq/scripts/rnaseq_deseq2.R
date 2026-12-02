#!/usr/bin/env Rscript
# Lab-standard differential expression from an nf-core/rnaseq star_salmon run (rnaseq/rnaseqDeseq2.mk).
#
# Method (the lab standard used in brca1_sting_rnaseq_Sonali, Q4/Q6, 2026-11):
#   Salmon quant.sf per sample -> tximport (transcript-length offsets kept, countsFromAbundance = "no")
#   -> genes with summed count >= min_count kept -> DESeq2 Wald test, design formula (default ~ group)
#   -> BH over the tested genes (DESeq2 independent filtering)
#   -> DEG = padj < 0.05 and |MLE log2 FC| > log2(1.5)
#   -> apeglm-shrunken log2 FC for display and for the GSEA ranking. Lab change to DESeq2's default:
#      if DESeq() replaced outlier counts (any group with >= 7 samples), apeglm is run on the replaced
#      counts, so the shrunken log2 FC agrees with the Wald test (see _docs/rnaseq_nfcore.md,
#      "Changes to DESeq2 defaults"; check: rnaseq/scripts/tests/deseq2_lfcshrink_outlier_check.R)
#   -> fgsea (minSize 3, maxSize 500, eps 0, seed 1) over MSigDB Hallmark (50 sets), BH over the 50,
#      genes ranked by shrunken log2 FC (one value per gene symbol: the largest |value|).
#
# usage: Rscript rnaseq_deseq2.R key=value ...
#   results=nfcore_rnaseq/results  design=rnaseq_design.tsv  contrast=group,BrSt,Br
#   formula="~ group"  species=mouse  padj=0.05  fc=1.5  min_count=10  gene_sets=<.gmt, optional>
#   outdir=rnaseq_deseq2  seed=1
# design file: tab-separated, columns sample and the contrast variable (plus any covariates in formula).
suppressPackageStartupMessages({
  library(data.table); library(tximport); library(DESeq2); library(fgsea); library(ggplot2); library(ggrepel)
})

args <- list(results = "nfcore_rnaseq/results", design = "rnaseq_design.tsv", contrast = NA, formula = NA,
             species = "mouse", padj = "0.05", fc = "1.5", min_count = "10", gene_sets = "",
             outdir = "rnaseq_deseq2", seed = "1")
for (a in commandArgs(trailingOnly = TRUE)) {
  kv <- regmatches(a, regexpr("=", a), invert = TRUE)[[1]]
  if (length(kv) != 2 || !(kv[1] %in% names(args))) stop("unknown argument: ", a)
  args[[kv[1]]] <- kv[2]
}
say <- function(...) cat(sprintf("[rnaseq_deseq2 %s] ", format(Sys.time(), "%H:%M:%S")), sprintf(...), "\n", sep = "")
if (is.na(args$contrast)) stop("contrast=<variable>,<test level>,<reference level> is required, e.g. contrast=group,BrSt,Br")
ctr <- strsplit(args$contrast, ",")[[1]]; stopifnot(length(ctr) == 3)
var <- ctr[1]; lvl_test <- ctr[2]; lvl_ref <- ctr[3]
form <- if (is.na(args$formula) || args$formula == "") paste("~", var) else args$formula
PADJ <- as.numeric(args$padj); FC <- log2(as.numeric(args$fc)); MINC <- as.numeric(args$min_count)
OUT <- args$outdir; dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
counts_log <- data.table(step = character(), n = numeric(), note = character())
log_n <- function(step, n, note) { counts_log <<- rbind(counts_log, data.table(step = step, n = n, note = note)); say("%s: %s (%s)", step, format(n, big.mark = ","), note) }

# ---------------------------------------------------------------- design
ss <- fread(args$design, colClasses = "character")
if (!all(c("sample", var) %in% names(ss))) stop("design file needs columns 'sample' and '", var, "'")
if (anyDuplicated(ss$sample)) stop("duplicate samples in the design file")
if (!all(c(lvl_test, lvl_ref) %in% ss[[var]])) stop("levels ", lvl_test, " and ", lvl_ref, " must both occur in column ", var)
ss[[var]] <- factor(ss[[var]], levels = c(lvl_ref, setdiff(unique(ss[[var]]), lvl_ref)))
log_n("samples_in_design", nrow(ss), paste(sprintf("%s=%d", names(table(ss[[var]])), table(ss[[var]])), collapse = " "))

# ---------------------------------------------------------------- Salmon -> genes
SD <- file.path(args$results, "star_salmon")
files <- setNames(file.path(SD, ss$sample, "quant.sf"), ss$sample)
miss <- files[!file.exists(files)]
if (length(miss)) stop("quant.sf missing for: ", paste(names(miss), collapse = " "))
t2g <- fread(file.path(SD, "salmon.merged.tx2gene.tsv"))
stopifnot(all(c("transcript_id", "gene_id", "gene_name") %in% names(t2g)), !anyDuplicated(t2g$transcript_id))
sym <- unique(t2g[, .(gene_id, gene_name)])[!duplicated(gene_id)]; sym <- setNames(sym$gene_name, sym$gene_id)
txi <- tximport(files, type = "salmon", tx2gene = t2g[, .(transcript_id, gene_id)], countsFromAbundance = "no")
log_n("genes_after_tximport", nrow(txi$counts), "transcripts summed to genes")

dds <- DESeqDataSetFromTximport(txi, colData = as.data.frame(ss), design = as.formula(form))
keep <- rowSums(counts(dds)) >= MINC
dds <- dds[keep, ]
log_n("genes_after_prefilter", nrow(dds), sprintf("summed count >= %g over all samples", MINC))
dds <- DESeq(dds, quiet = TRUE)

# ---------------------------------------------------------------- test
res <- results(dds, contrast = c(var, lvl_test, lvl_ref), alpha = PADJ)
coef <- paste0(var, "_", make.names(lvl_test), "_vs_", make.names(lvl_ref))
if (!(coef %in% resultsNames(dds))) stop("coefficient ", coef, " not in resultsNames: ", paste(resultsNames(dds), collapse = ", "))
# DESeq() replaces Cook's outlier counts in groups of >= 7 samples (minReplicatesForReplace = 7) and fits
# dispersions and the Wald test on the replaced counts, but counts(dds) keeps the original counts and
# lfcShrink(type = "apeglm") reads counts(dds). The shrunken log2 FC can then have the opposite sign to
# the Wald statistic (DESeq2 1.46.0; reproduced in an 8 v 8 simulation: 61 of 1,809 padj < 0.05 genes).
# Lab fix (2026-12-02): shrink on the replaced counts, the same counts the Wald test used.
# Without replacement (all groups < 7 samples) the object is unchanged.
n_replaced <- if (!is.null(mcols(dds)$replace)) sum(mcols(dds)$replace, na.rm = TRUE) else 0
log_n("genes_with_replaced_outlier_count", n_replaced,
      "DESeq2 Cook's outlier replacement (groups of >= 7 samples); apeglm run on the replaced counts if > 0")
dds_shrink <- dds
if ("replaceCounts" %in% assayNames(dds)) counts(dds_shrink) <- assays(dds)[["replaceCounts"]]
shr <- lfcShrink(dds_shrink, coef = coef, type = "apeglm", quiet = TRUE)
de <- data.table(gene_id = rownames(res), gene_name = unname(sym[rownames(res)]), baseMean = res$baseMean,
                 log2FC = res$log2FoldChange, log2FC_shrunk = shr$log2FoldChange, lfcSE = res$lfcSE,
                 stat = res$stat, pvalue = res$pvalue, padj = res$padj)
de[, DEG := !is.na(padj) & padj < PADJ & abs(log2FC) > FC]
n_sign_disagree <- de[!is.na(padj) & padj < PADJ & sign(log2FC_shrunk) != sign(stat), .N]
log_n("padj_genes_shrunk_sign_opposite_to_stat", n_sign_disagree, "should be 0; see genes_with_replaced_outlier_count")
if (n_sign_disagree > 0) warning(n_sign_disagree, " genes with padj < cutoff have an apeglm log2 FC of opposite sign to the Wald statistic")
de[, direction := fifelse(DEG & log2FC > 0, paste("up in", lvl_test), fifelse(DEG & log2FC < 0, paste("down in", lvl_test), "not DEG"))]
de <- de[order(pvalue)]
n_tested <- de[!is.na(padj), .N]; n_up <- de[DEG & log2FC > 0, .N]; n_dn <- de[DEG & log2FC < 0, .N]
log_n("genes_tested", n_tested, "padj not NA after DESeq2 independent filtering; BH over these")
log_n("genes_padj_below_cutoff", de[!is.na(padj) & padj < PADJ, .N], sprintf("padj < %g", PADJ))
log_n("DEG_up", n_up, sprintf("padj < %g and log2FC > log2(%s), higher in %s", PADJ, args$fc, lvl_test))
log_n("DEG_down", n_dn, sprintf("padj < %g and log2FC < -log2(%s), lower in %s", PADJ, args$fc, lvl_test))
stopifnot(n_up + n_dn <= n_tested)
fwrite(de, file.path(OUT, "de_all_genes.tsv.gz"), sep = "\t")
fwrite(de[DEG == TRUE & log2FC > 0], file.path(OUT, "deg_up.tsv"), sep = "\t")
fwrite(de[DEG == TRUE & log2FC < 0], file.path(OUT, "deg_down.tsv"), sep = "\t")
fwrite(data.table(gene_id = rownames(txi$counts), gene_name = unname(sym[rownames(txi$counts)]), round(txi$counts, 3)),
       file.path(OUT, "gene_counts_salmon.tsv.gz"), sep = "\t")
fwrite(data.table(gene_id = rownames(dds), gene_name = unname(sym[rownames(dds)]), counts(dds, normalized = TRUE)),
       file.path(OUT, "gene_counts_normalised.tsv.gz"), sep = "\t")
saveRDS(dds, file.path(OUT, "dds.rds"))

# ---------------------------------------------------------------- GSEA, MSigDB Hallmark
if (nzchar(args$gene_sets)) {
  l <- strsplit(readLines(args$gene_sets), "\t"); sets <- setNames(lapply(l, function(x) unique(x[-(1:2)])), vapply(l, `[`, "", 1))
  fam <- basename(args$gene_sets)
} else {
  suppressPackageStartupMessages(library(msigdbr))
  m <- if (args$species == "mouse") msigdbr(species = "Mus musculus", db_species = "MM", collection = "MH") else
       if (args$species == "human") msigdbr(species = "Homo sapiens", collection = "H") else stop("species must be mouse or human")
  sets <- lapply(split(m$gene_symbol, m$gs_name), unique); fam <- sprintf("MSigDB Hallmark (%s, msigdbr %s)", args$species, packageVersion("msigdbr"))
}
rk <- de[!is.na(stat) & !is.na(log2FC_shrunk) & !is.na(gene_name) & gene_name != ""]
rk <- rk[, .(v = log2FC_shrunk[which.max(abs(log2FC_shrunk))]), by = gene_name]
ranks <- sort(setNames(rk$v, rk$gene_name), decreasing = TRUE)
log_n("gsea_ranked_genes", length(ranks), "genes with a Wald statistic and a symbol; one value per symbol (largest |shrunken log2FC|)")
set.seed(as.integer(args$seed))
gs <- fgsea(sets, ranks, minSize = 3, maxSize = 500, eps = 0)
log_n("gsea_sets_tested", nrow(gs), paste(fam, "; BH over these sets"))
gs[, leadingEdge := vapply(leadingEdge, paste, "", collapse = ",")]
gs[, family := fam]
fwrite(gs[order(pval)], file.path(OUT, "fgsea_hallmark.tsv"), sep = "\t")

# ---------------------------------------------------------------- figures (each with its _data.csv)
vd <- de[!is.na(padj)]
lab <- head(vd[DEG == TRUE][order(pvalue)], 25)
p <- ggplot(vd, aes(log2FC, -log10(pvalue), colour = direction)) + geom_point(size = .5, alpha = .6) +
  scale_colour_manual(values = setNames(c("#C0392B", "#2471A3", "grey75"), c(paste("up in", lvl_test), paste("down in", lvl_test), "not DEG")), name = NULL) +
  geom_vline(xintercept = c(-FC, FC), linetype = 2, linewidth = .3) +
  geom_text_repel(data = lab, aes(label = gene_name), size = 2.5, colour = "black", max.overlaps = 40, seed = 1) +
  labs(x = sprintf("log2 fold change, %s v %s (DESeq2 MLE)", lvl_test, lvl_ref), y = "-log10 p (Wald)",
       title = sprintf("%s v %s: %d up, %d down (padj < %g, |FC| > %s)", lvl_test, lvl_ref, n_up, n_dn, PADJ, args$fc),
       subtitle = sprintf("DESeq2 Wald test, BH over %s tested genes; %s", format(n_tested, big.mark = ","), form)) + theme_bw()
ggsave(file.path(OUT, "volcano.png"), p, width = 7, height = 5.5, dpi = 150)
fwrite(vd[, .(gene_id, gene_name, baseMean, log2FC, log2FC_shrunk, pvalue, padj, direction)], file.path(OUT, "volcano_data.csv"))

vsd <- vst(dds, blind = TRUE)
pc <- prcomp(t(assay(vsd)[head(order(rowVars(assay(vsd)), decreasing = TRUE), 500), ]))
ve <- round(100 * pc$sdev^2 / sum(pc$sdev^2), 1)
pd <- data.table(sample = colnames(vsd), PC1 = pc$x[, 1], PC2 = pc$x[, 2], level = as.character(colData(vsd)[[var]]))
p <- ggplot(pd, aes(PC1, PC2, colour = level, label = sample)) + geom_point(size = 2.5) + geom_text_repel(size = 2.7, seed = 1) +
  labs(x = sprintf("PC1 (%.1f%%)", ve[1]), y = sprintf("PC2 (%.1f%%)", ve[2]), colour = var,
       title = "PCA, 500 most variable genes (VST, blind)") + theme_bw()
ggsave(file.path(OUT, "pca.png"), p, width = 6, height = 4.8, dpi = 150)
fwrite(pd, file.path(OUT, "pca_data.csv"))

# ---------------------------------------------------------------- record
fwrite(counts_log, file.path(OUT, "counts_ledger.tsv"), sep = "\t")
writeLines(c(sprintf("results\t%s", normalizePath(args$results)), sprintf("design\t%s", normalizePath(args$design)),
             sprintf("formula\t%s", form), sprintf("contrast\t%s v %s (variable %s)", lvl_test, lvl_ref, var),
             sprintf("deg_rule\tpadj < %g and |log2FC| > log2(%s)", PADJ, args$fc), sprintf("prefilter\tsummed count >= %g", MINC),
             sprintf("gsea\tfgsea, %s, ranks = apeglm log2FC, minSize 3, maxSize 500, eps 0, seed %s", fam, args$seed),
             sprintf("apeglm_counts\t%s", if (n_replaced > 0) sprintf("replaced counts (%d genes had an outlier count replaced by DESeq2)", n_replaced) else "original counts (DESeq2 replaced no count)")),
           file.path(OUT, "run_parameters.tsv"))
writeLines(capture.output(sessionInfo()), file.path(OUT, "sessionInfo.txt"))
say("done: %d tested, %d up, %d down; outputs in %s", n_tested, n_up, n_dn, OUT)
