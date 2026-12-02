#!/usr/bin/env python
"""Write the nf-core/rnaseq samplesheet from the project's sample.fastq.yaml.

One row per sample and FASTQ pair (lane); nf-core/rnaseq merges the lanes of a
sample. Relative FASTQ paths are made absolute from the project directory.
Stops with an explicit error if a sample has no FASTQ entry or a file is missing.

usage: write_samplesheet.py --fastq_yaml sample.fastq.yaml --samples "S1 S2" \
           --strandedness auto --out nfcore_rnaseq/samplesheet.csv
Python 2.7 and 3 compatible.
"""
from __future__ import print_function
import argparse
import os
import sys

import yaml

STRANDEDNESS = ('auto', 'forward', 'reverse', 'unstranded')


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument('--fastq_yaml', required=True)
    p.add_argument('--samples', required=True, help='space-separated sample names (make SAMPLES)')
    p.add_argument('--strandedness', default='auto', choices=STRANDEDNESS)
    p.add_argument('--out', required=True)
    a = p.parse_args()

    with open(a.fastq_yaml) as fh:
        fq = yaml.safe_load(fh) or {}
    samples = a.samples.split()
    if not samples:
        sys.exit('write_samplesheet: no samples given (is SAMPLES empty?)')
    missing = [s for s in samples if s not in fq]
    if missing:
        sys.exit('write_samplesheet: no FASTQ entry in {} for: {}'.format(a.fastq_yaml, ' '.join(missing)))

    rows = []
    for s in samples:
        for pair in fq[s]:
            if len(pair) != 2:
                sys.exit('write_samplesheet: {} has an entry that is not an [R1, R2] pair: {}'.format(s, pair))
            r1, r2 = [os.path.abspath(f) for f in pair]
            for f in (r1, r2):
                if not os.path.isfile(f):
                    sys.exit('write_samplesheet: FASTQ not found: {}'.format(f))
            rows.append((s, r1, r2, a.strandedness))

    tmp = a.out + '.tmp'
    with open(tmp, 'w') as out:
        out.write('sample,fastq_1,fastq_2,strandedness\n')
        for r in rows:
            out.write(','.join(r) + '\n')
    os.rename(tmp, a.out)
    print('write_samplesheet: {} samples, {} FASTQ pairs -> {}'.format(len(samples), len(rows), a.out), file=sys.stderr)


if __name__ == '__main__':
    main()
