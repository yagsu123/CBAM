"""Draws Fig. 1 from the LATEST STORED RUN and refuses to draw if the run is stale (Sec. V-A).
Usage: python3 plot_fig1.py   (needs the `mariadb`/`mysql` client and matplotlib)"""
import subprocess, sys, matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
CLI = "mariadb" if subprocess.run("which mariadb", shell=True, capture_output=True).returncode == 0 else "mysql"
def q(sql):
    out = subprocess.run([CLI, "-u", "root", "-B", "-N", "mobo_carbon", "-e", sql], capture_output=True, text=True, check=True).stdout
    return [l.split("\t") for l in out.strip().splitlines()]
status = q("SELECT status FROM v_model_run_status")[0][0]
if status != "current":
    sys.exit("Refusing to plot: latest stored run is " + status)
names = {"B860-ASR":"ASRock B860 Pro RS WiFi","B860-ASUS":"ASUS PRIME B860-PLUS WIFI","B860-GB":"GIGABYTE B860 EAGLE WIFI6E","B860-MSI":"MSI PRO B860-P WIFI"}
rows = [(names[r[0]], float(r[1]), float(r[2]), float(r[3])) for r in q("SELECT config_code,p_low,p_typ_partial,p_high_partial FROM v_model_latest ORDER BY FIELD(config_code,'B860-ASR','B860-ASUS','B860-GB','B860-MSI')")]
G,B,O = "#1b9e77","#2c6fbb","#e6692a"
fig, ax = plt.subplots(figsize=(7.0,3.1), dpi=200)
for i,(n,lo,ty,hi) in enumerate(rows):
    y = len(rows)-1-i
    ax.hlines(y, lo, hi, color="#bbbbbb", lw=4, zorder=1)
    ax.scatter([lo],[y],c=G,s=28,zorder=3); ax.scatter([ty],[y],c=B,s=28,zorder=3); ax.scatter([hi],[y],c=O,s=34,marker="s",zorder=3)
    ax.annotate("", xy=(hi+4.2,y), xytext=(hi+0.25,y), arrowprops=dict(arrowstyle="->", ls="--", color="#666", lw=1))
    ax.text(lo,y+0.22,f"{lo:.2f}",fontsize=7,ha="center",color=G); ax.text(ty,y-0.36,f"{ty:.2f}",fontsize=7,ha="center",color=B); ax.text(hi,y+0.22,f"{hi:.2f}",fontsize=7,ha="center",color=O)
ax.set_yticks(range(len(rows))); ax.set_yticklabels([r[0] for r in rows][::-1], fontsize=8)
ax.set_xlim(-0.3,21); ax.set_ylim(-0.7,len(rows)-0.3)
ax.set_xlabel("Board power excluding CPU (W DC)", fontsize=8); ax.tick_params(axis="x", labelsize=8)
for s in ("top","right"): ax.spines[s].set_visible(False)
ax.text(20.9,-0.62,"dashed arrow: true high total unbounded",fontsize=6.5,ha="right",color="#555")
ax.legend(handles=[Line2D([],[],marker="o",ls="",color=G,label="Lower bound (documented parts, missing = 0)"),
                   Line2D([],[],marker="o",ls="",color=B,label="Typical, documented parts only"),
                   Line2D([],[],marker="s",ls="",color=O,label="Max/design, documented parts only (6 W PCH design reference unscaled)")],
          loc="upper center", bbox_to_anchor=(0.45,-0.22), ncol=1, fontsize=7, frameon=False)
fig.tight_layout(); fig.savefig("fig1_corrected.pdf"); fig.savefig("fig1_corrected.png")
print("Fig. 1 drawn from stored run", q("SELECT run_id FROM v_model_run_status")[0][0])
