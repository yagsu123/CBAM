"""Figures for the paper. Each figure is computed only from results/tables/*.csv (outputs of analysis.py).
Equation numbers refer to the paper and to model.py."""
import json, os
import numpy as np, pandas as pd
import matplotlib; matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D

T = 'results/tables/'; F = 'results/figures/'; os.makedirs(F, exist_ok=True)
PAL = ['#2a78d6', '#eb6834', '#1baf7a', '#eda100', '#e87ba4', '#008300']
MK = ['o', 's', '^', 'D', 'v', 'P']
SEC = ['Cement', 'Aluminium', 'Fertilisers', 'Iron & steel', 'Hydrogen']
SEC4 = SEC[:4]
COL = dict(zip(SEC, PAL)); MKS = dict(zip(SEC, MK))
PHI = {2026: .975, 2027: .95, 2028: .90, 2029: .775, 2030: .515, 2031: .39, 2032: .265, 2033: .14, 2034: 0.0}
plt.rcParams.update({'font.family': 'serif', 'font.size': 8, 'axes.titlesize': 8, 'axes.labelsize': 8,
                     'xtick.labelsize': 7, 'ytick.labelsize': 7, 'legend.fontsize': 7, 'axes.spines.top': True,
                     'axes.spines.right': True, 'axes.linewidth': 0.6, 'axes.edgecolor': '0.25',
                     'xtick.direction': 'in', 'ytick.direction': 'in',
                     'savefig.bbox': 'tight', 'savefig.pad_inches': 0.04, 'lines.linewidth': 1.2})
SHORT = {'Russian Federation': 'Russia', 'Korea, Republic of (South Korea)': 'South Korea', 'United Arab Emirates': 'UAE',
         'Trinidad and Tobago': 'Trinidad & T.', 'United Kingdom': 'UK', 'United States': 'USA', 'Bosnia and Herzegovina': 'Bosnia & H.',
         'Moldova, Republic of': 'Moldova', 'Viet Nam': 'Viet Nam'}
sh = lambda c: SHORT.get(c, c)


def shade(ax):
    ax.axvspan(2030.5, 2034.5, color='0.92', zorder=0, lw=0)


def fit_right(axes, name='', pad_px=4.0):
    """Widen the x-range until every annotation sits inside the axes frame. Axes sharing x move together."""
    fig = axes[0].figure
    for _ in range(12):
        fig.canvas.draw(); r = fig.canvas.get_renderer()
        over = 0.0
        for ax in axes:
            ab = ax.get_window_extent()
            for t in ax.texts:
                over = max(over, t.get_window_extent(r).x1 - (ab.x1 - pad_px))
        if over <= 0.5:
            return
        for ax in axes:
            ab = ax.get_window_extent(); x0, x1 = ax.get_xlim()
            ax.set_xlim(x0, x1 + over * (x1 - x0) / ab.width)
    print(f'  WARNING: {name} labels still overflow by {over:.1f} px')


def check_inside(fig, name):
    """Report any text drawn outside its own axes frame."""
    fig.canvas.draw(); r = fig.canvas.get_renderer()
    for i, ax in enumerate(fig.axes):
        ab = ax.get_window_extent()
        for t in ax.texts:
            tb = t.get_window_extent(r)
            side = [s for s, d in (('right', tb.x1 - ab.x1), ('left', ab.x0 - tb.x0),
                                   ('top', tb.y1 - ab.y1), ('bottom', ab.y0 - tb.y0)) if d > 0.5]
            if side:
                print(f'  WARNING: {name} axes {i}: text {t.get_text()[:20]!r} outside frame ({", ".join(side)})')


traj = pd.read_csv(T + 'sector_trajectory.csv'); t8 = pd.read_csv(T + 'sector_trajectory_cscf08.csv')
G = pd.read_csv(T + 'country_year_2024.csv')
RS = pd.read_csv(T + 'rank_stability.csv'); DR = pd.read_csv(T + 'drivers.csv')

# ---------- Fig 1: paid share (Eq. 7) and total liability (Eq. 5) by sector ----------
fig, ax = plt.subplots(2, 1, figsize=(3.35, 4.15), gridspec_kw={'hspace': 0.34})
for s in SEC:
    a = traj[traj.sector == s]; b = t8[(t8.sector == s) & t8.year.between(2030, 2034)]
    ax[0].plot(a.year, a.share, color=COL[s], marker=MKS[s], ms=3.2, label=s)
    ax[0].plot(b.year, b.share, color=COL[s], ls=':', lw=1)
    if s != 'Hydrogen':
        ax[1].plot(a.year, a.C / 1e9, color=COL[s], marker=MKS[s], ms=3.2)
        ax[1].plot(b.year, b.C / 1e9, color=COL[s], ls=':', lw=1)
        off = {'Cement': 1.07, 'Aluminium': 0.93}.get(s, 1.0)
        ax[1].annotate(s, (2034.15, a.C.iloc[-1] / 1e9 * off), color=COL[s], fontsize=6.5, va='center')
for k in (0, 1):
    shade(ax[k]); ax[k].set_xticks(range(2026, 2035)); ax[k].set_xticklabels([f"'{y % 100}" for y in range(2026, 2035)])
    ax[k].text(2032.5, 0.5 if k == 0 else 3.0, 'scenario\n(assumed CSCF)', ha='center', va='bottom', fontsize=6, color='0.35')
ax[0].set_ylabel('paid share $s_y$ (Eq. 7)'); ax[0].set_title('(a) Share of embedded emissions paid')
ax[0].legend(frameon=False, ncol=1, loc='lower right', bbox_to_anchor=(0.98, 0.12), handlelength=1.6)
ax[1].set_yscale('log'); ax[1].set_ylabel(r'$\sum_i C_{i,y}$, EUR bn (Eq. 5)'); ax[1].set_xlim(2025.6, 2036.3)
ax[1].set_title('(b) Total liability attached to extra-EU imports')
ax[1].set_yticks([0.5, 1, 2, 5, 10, 15]); ax[1].set_yticklabels(['0.5', '1', '2', '5', '10', '15'])
fit_right([ax[1]], 'fig1(b)'); check_inside(fig, 'fig1')
fig.savefig(F + 'fig1_share_total.pdf'); plt.close(fig)

# ---------- Fig 2: rank trajectories of the 2026 top-6 (ranks of Eq. 5) ----------
fig, axs = plt.subplots(1, 4, figsize=(7.0, 2.3), sharey=True)
for ax, s in zip(axs, SEC4):
    g = G[(G.sector == s) & (G.tonnes >= 1000)].copy()
    g['rank'] = g.groupby('year').C.rank(ascending=False, method='first')
    top = g[g.year == 2026].nsmallest(6, 'rank').country.tolist()
    for j, c in enumerate(top):
        x = g[g.country == c].sort_values('year')
        ax.plot(x.year, x['rank'], color=PAL[j], marker=MK[j], ms=2.8, lw=1)
        ax.annotate(sh(c), (2034.2, x['rank'].iloc[-1]), color=PAL[j], fontsize=6, va='center')
    shade(ax); ax.set_title(s); ax.set_xlim(2025.6, 2038.2); ax.set_xticks([2026, 2028, 2030, 2032, 2034])
    ax.set_xticklabels(["'26", "'28", "'30", "'32", "'34"])
axs[0].invert_yaxis(); axs[0].set_ylabel('rank of $C_{i,y}$ (1 = largest)'); axs[0].set_yticks(range(1, 9))
fit_right(list(axs), 'fig2'); check_inside(fig, 'fig2')
fig.savefig(F + 'fig2_ranks.pdf'); plt.close(fig)

# ---------- Fig 3: ranking stability metrics, range over trade years 2022-2024 ----------
fig, ax = plt.subplots(figsize=(3.4, 2.15))
metrics = [('spearman', r'Spearman $\rho$'), ('kendall_tau_b', r'Kendall $\tau_b$'), ('rbo', 'RBO$_{ext}$, $p=0.9$')]
y1s = [(2030, 'base: 2026 vs 2030', 'o'), (2034, 'scenario: 2026 vs 2034', 's')]
for i, s in enumerate(SEC4):
    for j, (m, lab) in enumerate(metrics):
        for k, (y1, ylab, mk) in enumerate(y1s):
            r = RS[(RS.sector == s) & (RS.y1 == y1) & ((RS.cscf_post2030.isna()) | (RS.cscf_post2030 == 1.0))]
            x = i + (j - 1) * 0.25 + (k - 0.5) * 0.09
            v = r[r.trade_year == 2024][m].iloc[0]
            ax.vlines(x, r[m].min(), r[m].max(), color=PAL[j], lw=0.9)
            ax.plot(x, v, marker=mk, color=PAL[j], ms=3.3, mfc=PAL[j] if k == 0 else 'white')
ax.set_xticks(range(4)); ax.set_xticklabels(SEC4); ax.set_ylim(0.70, 1.005); ax.set_ylabel('similarity of country rankings')
h = [Line2D([], [], color=PAL[j], marker='o', ls='', ms=3.3, label=l) for j, (_, l) in enumerate(metrics)]
h += [Line2D([], [], color='0.3', marker=mk, mfc='0.3' if k == 0 else 'white', ls='', ms=3.3, label=l) for k, (_, l, mk) in enumerate(y1s)]
ax.legend(handles=h, frameon=False, ncol=2, loc='lower center', fontsize=5.6, columnspacing=0.8, handletextpad=0.2, borderaxespad=0.4)
check_inside(fig, 'fig3')
fig.savefig(F + 'fig3_stability.pdf'); plt.close(fig)

# ---------- Fig 4: variance decomposition of ln C (identity C = P M (E/M) s) ----------
fig, ax = plt.subplots(figsize=(3.4, 1.9))
comp = [('volume', r'volume $\ln M$'), ('intensity', r'intensity $\ln(E/M)$'), ('paid_share', r'paid share $\ln s$')]
xt, xl = [], []
for i, s in enumerate(SEC4):
    for k, y in enumerate([2026, 2030, 2034]):
        r = DR[(DR.sector == s) & (DR.year == y)].iloc[0]; x = i * 3.6 + k
        pos, neg = 0, 0
        for j, (c, _) in enumerate(comp):
            v = r[c]
            if v >= 0: ax.bar(x, v, bottom=pos, color=PAL[j], width=0.85); pos += v
            else: ax.bar(x, v, bottom=neg, color=PAL[j], width=0.85); neg += v
        xt.append(x); xl.append(f"'{y % 100}")
    ax.text(i * 3.6 + 1, 1.06, s, ha='center', fontsize=7)
ax.set_xticks(xt); ax.set_xticklabels(xl, fontsize=6); ax.set_ylim(-0.05, 1.52); ax.axhline(0, color='0.3', lw=0.5)
ax.set_ylabel(r'share of var$(\ln C_{i,y})$')
ax.legend(handles=[plt.Rectangle((0, 0), 1, 1, color=PAL[j]) for j in range(3)], labels=[l for _, l in comp],
          frameon=False, ncol=3, loc='upper center', fontsize=6.2, handlelength=1, columnspacing=0.9,
          handletextpad=0.3, borderaxespad=0.3)
check_inside(fig, 'fig4')
fig.savefig(F + 'fig4_drivers.pdf'); plt.close(fig)

# ---------- Fig 5: swap mechanism (Eqs. 8-9), Fertilisers, China vs Morocco ----------
# Fertiliser mark-up is 1 % in every year and no fertiliser benchmark is route-dependent, so E and B are the same in
# every year and C is exactly linear in kappa = phi*CSCF (Eq. 8). The line is drawn over kappa; markers are the legal years.
g = G[G.sector == 'Fertilisers']
r = g[g.year == 2030].set_index('country')
pair = ['China', 'Morocco']
k = np.linspace(1.0, 0.0, 101)
fig, ax = plt.subplots(figsize=(3.4, 1.95))
for j, c in enumerate(pair):
    ax.plot(k, 75.36 * (r.E[c] - k * r.B[c]) / 1e6, color=PAL[j], lw=1.1, label=c)
    x = g[g.country == c].sort_values('year')
    ax.plot(x.year.map(PHI), x.C / 1e6, ls='', marker=MK[j], color=PAL[j], ms=3.2)
phistar = (r.E['China'] - r.E['Morocco']) / (r.B['China'] - r.B['Morocco'])
ax.axvline(phistar, color='0.4', lw=0.6, ls='--')
ax.axvspan(0.39, -0.02, color='0.92', lw=0, zorder=0)
ax.set_xlim(1.0, -0.02); ax.set_xlabel(r'$\kappa_y=\varphi_y\,CSCF_y$ (markers: 2026 ... 2034)')
ax.set_ylabel('$C_{i,y}$, EUR m (Eq. 5)'); ax.legend(frameon=False, loc='upper left')
ax.annotate(f'$\\kappa^*$ = {phistar:.3f} (Eq. 9)\n2028: 0.900, 2029: 0.775', xy=(phistar, 75.36 * (r.E['China'] - phistar * r.B['China']) / 1e6),
            xytext=(0.97, 55), fontsize=6.3, arrowprops=dict(arrowstyle='->', lw=0.6))
check_inside(fig, 'fig5')
fig.savefig(F + 'fig5_swap.pdf'); plt.close(fig)
json.dump(dict(pair='Fertilisers: China vs Morocco', kappa_star=phistar, E_CN=r.E['China'], E_MA=r.E['Morocco'],
               B_CN=r.B['China'], B_MA=r.B['Morocco']), open('results/fig5_values.json', 'w'), indent=1)
print('kappa* CN-MA', phistar)

# ---------- Fig 6: distribution of trade-weighted average exposure cbar (Eq. 6) ----------
fig, ax = plt.subplots(figsize=(3.4, 1.95))
rng = np.random.default_rng(0)
for i, s in enumerate(SEC4):
    for k, y in enumerate([2026, 2030, 2034]):
        x = G[(G.sector == s) & (G.year == y) & (G.tonnes >= 1000) & (G.C > 0)].cbar
        pos = i * 3.6 + k
        ax.boxplot(x, positions=[pos], widths=0.7, showfliers=False, patch_artist=True,
                   boxprops=dict(facecolor='white', edgecolor=PAL[k], lw=0.8), medianprops=dict(color=PAL[k], lw=1.2),
                   whiskerprops=dict(color=PAL[k], lw=0.7), capprops=dict(color=PAL[k], lw=0.7))
        ax.scatter(pos + rng.uniform(-0.22, 0.22, len(x)), x, s=2.5, color=PAL[k], alpha=0.6, lw=0, marker=MK[k])
    ax.text(i * 3.6 + 1, 1500, s, ha='center', fontsize=7)
ax.set_yscale('log'); ax.set_ylim(0.8, 2500); ax.set_xticks([i * 3.6 + k for i in range(4) for k in range(3)])
ax.set_xticklabels(["'26", "'30", "'34"] * 4, fontsize=6); ax.set_ylabel(r'$\bar c_{i,y}$, EUR/t (Eq. 6)')
ax.set_yticks([1, 10, 100, 1000]); ax.set_yticklabels(['1', '10', '100', '1000'])
ax.axvspan(-0.5 + 2, 0.5 + 2, color='0.92', lw=0, zorder=0)
for i in range(4): ax.axvspan(i * 3.6 + 1.5, i * 3.6 + 2.5, color='0.92', lw=0, zorder=0)
fit_right([ax], 'fig6'); check_inside(fig, 'fig6')
fig.savefig(F + 'fig6_cbar.pdf'); plt.close(fig)

# ---------- Fig 7: stability by outcome measure (C primary, cbar secondary, C per EUR tertiary) ----------
OC = pd.read_csv(T + 'outcome_measures.csv'); OC = OC[OC.outcome.isin(['C', 'cbar', 'C_per_eur'])]
labs = {'C': r'total $C$', 'cbar': r'per tonne $\bar c$', 'C_per_eur': r'per EUR $C/V$'}
fig, axs = plt.subplots(1, 2, figsize=(3.45, 2.05), sharey=False)
for ax, m, yl in zip(axs, ['spearman', 'rbo'], [r'Spearman $\rho$', r'RBO$_{ext}$, $p=0.9$']):
    for j, oc in enumerate(['C', 'cbar', 'C_per_eur']):
        for i, s in enumerate(SEC4):
            for k, y1 in enumerate([2030, 2034]):
                v = OC[(OC.sector == s) & (OC.outcome == oc) & (OC.y1 == y1)][m].iloc[0]
                ax.plot(i + (j - 1) * 0.24, v, marker=MK[j], color=PAL[j], ms=3.4, mfc=PAL[j] if k == 0 else 'white', ls='')
    ax.set_xticks(range(4)); ax.set_xticklabels(['Cem.', 'Alu.', 'Fert.', 'Steel'], fontsize=6.5)
    ax.set_title(yl, fontsize=7.5); ax.set_ylim(0.28, 1.04); ax.axhline(1, color='0.85', lw=0.5)
h = [Line2D([], [], color=PAL[j], marker=MK[j], ls='', ms=3.4, label=labs[o]) for j, o in enumerate(['C', 'cbar', 'C_per_eur'])]
h2 = [Line2D([], [], color='0.3', marker='o', ls='', ms=3.4, label='2026 vs 2030'),
      Line2D([], [], color='0.3', marker='o', mfc='white', ls='', ms=3.4, label='2026 vs 2034')]
axs[0].legend(handles=h, frameon=False, ncol=1, loc='lower left', fontsize=5.6, handletextpad=0.25, borderaxespad=0.35, labelspacing=0.3)
axs[1].legend(handles=h2, frameon=False, ncol=1, loc='lower left', fontsize=5.6, handletextpad=0.25, borderaxespad=0.35, labelspacing=0.3)
fig.tight_layout(w_pad=0.6)
check_inside(fig, 'fig7')
fig.savefig(F + 'fig7_outcomes.pdf'); plt.close(fig)

# ---------- Fig 2 (column version): rank trajectories, 2 x 2 panels for single-column placement ----------
fig, axs = plt.subplots(2, 2, figsize=(3.45, 3.3), sharey=True, sharex=True)
for ax, s in zip(axs.flat, SEC4):
    g = G[(G.sector == s) & (G.tonnes >= 1000)].copy()
    g['rank'] = g.groupby('year').C.rank(ascending=False, method='first')
    top = g[g.year == 2026].nsmallest(6, 'rank').country.tolist()
    for j, c in enumerate(top):
        x = g[g.country == c].sort_values('year')
        ax.plot(x.year, x['rank'], color=PAL[j], marker=MK[j], ms=2.2, lw=0.9)
        ax.annotate(sh(c), (2034.3, x['rank'].iloc[-1]), color=PAL[j], fontsize=5.2, va='center')
    shade(ax); ax.set_title(s, fontsize=7, pad=2); ax.set_xlim(2025.6, 2039.6); ax.set_xticks([2026, 2030, 2034])
    ax.set_xticklabels(["'26", "'30", "'34"], fontsize=6)
axs[0, 0].invert_yaxis(); axs[0, 0].set_yticks(range(1, 9))
for a in axs[:, 0]: a.set_ylabel('rank of $C_{i,y}$', fontsize=7)
fig.tight_layout(h_pad=0.6, w_pad=0.3)
fit_right(list(axs.flat), 'fig2_col'); check_inside(fig, 'fig2_col')
fig.savefig(F + 'fig2_ranks_col.pdf'); plt.close(fig)
