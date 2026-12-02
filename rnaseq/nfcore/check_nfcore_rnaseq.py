#!/usr/bin/env python
"""Acceptance checks for an nf-core/rnaseq star_salmon run (rnaseq/nfcoreRnaseq.mk).

Writes one row per sample (reads, mapping, strandedness) and one summary block of
run-level checks. Exits 1 if any check fails, so make does not mark the target done.

Checks (all from files nf-core/rnaseq writes; learnt from the IGO 18879 pilot, 2026-11-27):
  run    pipeline version in software_versions equals the requested release
  run    params JSON and execution trace present (the run is documented)
  sample quant.sf present and non-empty (Salmon counts exist)
  sample STAR saw exactly the pairs Trim Galore kept: STAR input reads ==
         Trim Galore pairs processed - pairs removed (no reads lost between steps)
  run    one library type for all samples (Salmon lib_format_counts expected_format);
         a mix usually means a samplesheet error
Reported, not checked: uniquely mapped % of trimmed pairs, pairs removed by trimming %,
Salmon percent_mapped (a share of the STAR transcriptome alignments, not of the FASTQ pairs).

usage: check_nfcore_rnaseq.py --results nfcore_rnaseq/results --samples "S1 S2" \
           --version 3.28.0 --out nfcore_rnaseq/acceptance_checks.tsv
Python 2.7 and 3 compatible.
"""
from __future__ import print_function
import argparse
import glob
import json
import os
import re
import sys


def read_int(text, pattern):
    m = re.search(pattern, text)
    return int(m.group(1).replace(',', '')) if m else None


def trim_counts(results, s):
    """pairs processed and pairs removed, from the Trim Galore reports of one sample."""
    r1 = glob.glob(os.path.join(results, 'trimgalore', s + '_trimmed_1*trimming_report.txt')) + \
        glob.glob(os.path.join(results, 'trimgalore', s + '_1*trimming_report.txt'))
    r2 = glob.glob(os.path.join(results, 'trimgalore', s + '_trimmed_2*trimming_report.txt')) + \
        glob.glob(os.path.join(results, 'trimgalore', s + '_2*trimming_report.txt'))
    if not r1 or not r2:
        return None, None
    t1, t2 = open(r1[0]).read(), open(r2[0]).read()
    processed = read_int(t1, r'Total reads processed:\s+([\d,]+)')
    removed = read_int(t2, r'pairs removed because at least one read was shorter[^\n]*\n\s*([\d,]+)')
    return processed, removed


def star_log(results, s):
    f = os.path.join(results, 'star_salmon', 'log', s + '.Log.final.out')
    if not os.path.isfile(f):
        return None, None
    t = open(f).read()
    n_in = read_int(t, r'Number of input reads \|\s*([\d,]+)')
    m = re.search(r'Uniquely mapped reads % \|\s*([\d.]+)%', t)
    return n_in, (float(m.group(1)) if m else None)


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument('--results', required=True)
    p.add_argument('--samples', required=True)
    p.add_argument('--version', required=True, help='requested nf-core/rnaseq release, e.g. 3.28.0')
    p.add_argument('--out', required=True)
    a = p.parse_args()
    samples = a.samples.split()
    failures = []

    rows = []
    formats = {}
    for s in samples:
        q = os.path.join(a.results, 'star_salmon', s, 'quant.sf')
        quant_ok = os.path.isfile(q) and os.path.getsize(q) > 0
        if not quant_ok:
            failures.append('{}: quant.sf missing or empty ({})'.format(s, q))
        processed, removed = trim_counts(a.results, s)
        star_in, unique_pct = star_log(a.results, s)
        if processed is None or removed is None or star_in is None:
            reads_ok = False
            failures.append('{}: Trim Galore report or STAR Log.final.out missing'.format(s))
        else:
            reads_ok = star_in == processed - removed
            if not reads_ok:
                failures.append('{}: STAR input {} != Trim Galore kept {} ({} - {})'.format(
                    s, star_in, processed - removed, processed, removed))
        lib = os.path.join(a.results, 'star_salmon', s, 'lib_format_counts.json')
        fmt = json.load(open(lib)).get('expected_format') if os.path.isfile(lib) else None
        formats[s] = fmt
        meta = os.path.join(a.results, 'star_salmon', s, 'aux_info', 'meta_info.json')
        salmon_pct = json.load(open(meta)).get('percent_mapped') if os.path.isfile(meta) else None
        rows.append([s, processed, removed,
                     '{:.2f}'.format(100.0 * removed / processed) if processed and removed is not None else 'NA',
                     star_in, unique_pct, fmt,
                     '{:.1f}'.format(salmon_pct) if salmon_pct is not None else 'NA',
                     'yes' if quant_ok else 'no', 'yes' if reads_ok else 'no'])

    kinds = sorted(set(str(f) for f in formats.values()))
    if len(kinds) != 1 or kinds == ['None']:
        failures.append('library type differs between samples or is missing: {}'.format(
            ', '.join('{}={}'.format(k, v) for k, v in sorted(formats.items()))))

    versions = glob.glob(os.path.join(a.results, 'pipeline_info', '*software*versions*.yml'))
    vtext = open(versions[0]).read() if versions else ''
    m = re.search(r'nf-core/rnaseq:\s*v?([0-9][^\s-]*)', vtext)
    run_version = m.group(1) if m else 'NA'
    if run_version != a.version:
        failures.append('pipeline version {} != requested {}'.format(run_version, a.version))
    params = glob.glob(os.path.join(a.results, 'pipeline_info', 'params_*.json'))
    trace = glob.glob(os.path.join(a.results, 'pipeline_info', 'execution_trace_*.txt'))
    if not params or not trace:
        failures.append('pipeline_info: params JSON or execution trace missing')

    tmp = a.out + '.tmp'
    with open(tmp, 'w') as out:
        out.write('# nf-core/rnaseq acceptance checks; run version {}; library type {}; {}\n'.format(
            run_version, '/'.join(kinds), 'PASS' if not failures else 'FAIL'))
        for f in failures:
            out.write('# FAIL: {}\n'.format(f))
        out.write('\t'.join(['sample', 'trim_pairs_processed', 'trim_pairs_removed', 'trim_removed_pct',
                             'star_input_pairs', 'star_unique_pct_of_trimmed', 'salmon_library_type',
                             'salmon_percent_mapped_of_alignments', 'quant_sf_ok', 'star_input_equals_trim_kept']) + '\n')
        for r in rows:
            out.write('\t'.join('NA' if x is None else str(x) for x in r) + '\n')
    if failures:
        print('check_nfcore_rnaseq: FAIL\n  ' + '\n  '.join(failures), file=sys.stderr)
        print('check_nfcore_rnaseq: details in {}'.format(tmp), file=sys.stderr)
        sys.exit(1)
    os.rename(tmp, a.out)
    print('check_nfcore_rnaseq: PASS, {} samples, library type {}, version {} -> {}'.format(
        len(samples), kinds[0], run_version, a.out), file=sys.stderr)


if __name__ == '__main__':
    main()
