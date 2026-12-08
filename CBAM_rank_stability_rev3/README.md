# CBAM liability rankings under the free-allocation phase-out — revision 3

## Contents
- `data/raw_latest/` default values v2 (JSON transcription of the DG TAXUD file, with SOURCES.md and hashes) and Comext DS-045409 imports 2020-2024 (CSV), both from public mirrors (commits in MIRROR_COMMITS.txt)
- `data/raw/` official DG TAXUD benchmark workbook (6 Feb 2026), the earlier official default-value workbook (v1, for the version comparison) and an official Eurostat extraction (22085374, 12 steel codes, spot check only)
- `src/` all code; `results/` all outputs; `paper/` LaTeX sources, figures and PDFs

## Run (from this folder; `pip install -r requirements.txt`)
    python3 src/analysis.py            # Eqs. 1-10 and main statistics  -> results/tables, results/results.json
    python3 src/extended.py            # all-pairs threshold test, outcome measures, robustness, reallocation, mapping, manifest
    python3 src/build_validation_v2.py # results/CBAM_validation_v2.xlsx (check completed / validation pending per input, v1->v2 differences, gaps)
    python3 src/audit_inputs.py        # official Eurostat extract vs mirror (spot check) and product-to-benchmark assignment audit
    python3 src/figures.py             # figures from results/tables only (copy results/figures/*.pdf to paper/figures/)
    python3 src/build_supplement.py    # paper/CBAM_supplement_rev3.tex
    python3 src/check_numbers.py paper/CBAM_rank_stability_rev3.tex   # every printed number vs the outputs
    cd paper && pdflatex CBAM_rank_stability_rev3 && bibtex CBAM_rank_stability_rev3 && pdflatex CBAM_rank_stability_rev3 && pdflatex CBAM_rank_stability_rev3

## Still to do before submission
    python3 src/verify_official.py     # needs normal internet access: downloads the official DG TAXUD Excel and Eurostat data,
                                       # compares hashes and every value, and re-runs everything if anything differs
Until this has been run, default values and trade data carry the status 'Secondary-source cross-check completed; official-file comparison pending', and all empirical results are provisional. Benchmarks come from the official workbook (check for later versions pending).

## Licences
EUR-Lex texts: CC BY 4.0 / Commission Decision 2011/833/EU. DG TAXUD files: Decision 2011/833/EU. Eurostat: Eurostat re-use policy.
Annex III electricity values (IEA, CC BY-NC-SA) are not included.
