# Text fixes for paper_verified_scratch (9-page version)

Replace the old text with the new text. Section numbers are from the PDF.

## 1. Section VI-B, the sentence beginning "For ASRock ..."
OLD (ends with):
"... the documented high partial sum in stored run 1 is 6/0.80 + 0.7/0.80 + 5.082 = 13.46 W. For MSI the values are 1.5 + 0.018 = 1.52 W, 1.5 + 0.432 = 1.93 W and 6/0.80 + 2.1 = 9.60 W. Run 1 applied the regulator factor to the 6 W design reference; under the rule of Section III-E, which leaves design references unscaled, these sums are 11.96 W and 8.10 W (independently recomputed), and the figure will be redrawn from the next stored run."

NEW:
"... the documented high partial sum is 6 + 0.7/0.80 + 5.082 = 11.96 W, where the 6 W design reference enters unscaled (Section III-E). For MSI the values are 1.5 + 0.018 = 1.52 W, 1.5 + 0.432 = 1.93 W and 6 + 2.1 = 8.10 W."

## 2. Figure 1 caption
OLD: "... run 1 divides the 6 W design reference by 0.80 (see text). Dashed arrows: the true high total is unbounded."
NEW: "... the 6 W design reference enters the high partial sum unscaled (Section III-E). Dashed arrows: the true high total is unbounded."
Replace the image with fig1_corrected.pdf.

## 3. Run numbering
In a fresh install of the new package the corrected run is again "stored run 1" (the tests reset the counter), so "stored run 1" in Sec. V-A, Table IV, Table V and Sec. VI-C stays correct.

## 4. Section V-B, add one test to the list
Add after "...22 tests of the store, which reproduce stored values by hand calculation": "including a test that design references are never scaled by the regulator efficiency".
The new suite has 38 tests (09_tests.sql). Update the counts "31 tests ... and 22 tests" to your real totals.

## 5. "Base scenario" wording (Section VI-D, VII-C, VIII)
OLD: "3.6-23.0 kg ... in the base scenario" / "in the stored scenario"
NEW: "3.6-23.0 kg per board over five years at base usage and grid factor (8 h/day, weighted average), across all boundary scenarios S1-S4 (6.8-23.0 kg under S1 alone)"
Same fix for "3.6-23.0 t across 1000 desktops" in Section VII-C.

## 6. Data Availability
OLD: "...provided at a public, versioned repository (URL to be added)."
NEW (choose one):
- With a link: "...are provided at https://github.com/<your-account>/<repo> (version/tag <tag>)."
- Without a link yet: "The SQL scripts, stored results, source register and plotting script will be made available in a public repository upon acceptance."

## Not affected by the Figure 1 error
The shared B860 chipset cancels out of every difference, so Table V, k = 10.95 kg CO2/W, Figs. 2-3, the 3.6-23.0 kg range and the abstract numbers do not change.

## 7. Two open decisions to state in the paper (see README.md in the package)
- Codec: Table II says "chip" boundary, but the 1.25 W / 1.93 W typical sums do not divide it by eta_reg. Either mark it module-level in Table II, or change the sums to 1.33 W / 2.01 W.
- RTL8126: say explicitly that its unstated boundary is treated as module-level in the high sum (MSI 8.10 W); the strict reading of eq. (4) gives 8.63 W.
