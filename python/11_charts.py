"""
11_charts.py  (Task 7: 9 charts, every number comes from SQL; Python only plots)

Setup (once):   pip install pandas matplotlib psycopg2-binary
Run (PowerShell, from W:\\Projects\\ADBMS):
    $env:PGPASSWORD = "your_password"
    python python\\11_charts.py
Output: charts\\01_*.png ... 09_*.png  and  charts\\findings.txt (the numbers behind each chart,
use them to write the one-sentence finding under each chart in the report).
"""
import os
import psycopg2
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

OUT = "charts"
os.makedirs(OUT, exist_ok=True)

conn = psycopg2.connect(
    dbname=os.environ.get("PGDATABASE", "adbms_nhtsa"),
    user=os.environ.get("PGUSER", "postgres"),
    host=os.environ.get("PGHOST", "localhost"),
    port=os.environ.get("PGPORT", "5432"),
)
findings = open(os.path.join(OUT, "findings.txt"), "w", encoding="utf-8")


def q(sql):
    with conn.cursor() as cur:
        cur.execute("SET search_path = nhtsa, public")
        cur.execute(sql)
        cols = [d[0] for d in cur.description]
        return pd.DataFrame(cur.fetchall(), columns=cols)


def done(fig, name, title, df):
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, name), dpi=150)
    plt.close(fig)
    findings.write(f"=== {name}: {title}\n{df.head(15).to_string(index=False)}\n\n")
    print("saved", name)


plt.rcParams.update({"axes.spines.top": False, "axes.spines.right": False, "font.size": 10})

# 1 ---------------------------------------------------------------- complaints per year
d = q("""SELECT EXTRACT(YEAR FROM received_date)::int AS year, count(*) AS complaints
         FROM complaint GROUP BY 1 ORDER BY 1""")
fig, ax = plt.subplots(figsize=(9, 4.5))
ax.plot(d["year"], d["complaints"], marker="o", color="#1f77b4")
ax.set_title("Complaints received per year (the latest year is partial)")
ax.set_xlabel("Year received"); ax.set_ylabel("Complaints"); ax.grid(alpha=.3)
done(fig, "01_complaints_per_year.png", "Q: how has reporting volume changed since 1995?", d)

# 2 ---------------------------------------------------------------- top makes
d = q("""SELECT mk.make_name AS make, count(*) AS complaints
         FROM complaint c JOIN vehicle_model vm USING (model_id) JOIN make mk USING (make_id)
         GROUP BY 1 ORDER BY 2 DESC LIMIT 10""")
fig, ax = plt.subplots(figsize=(8, 4.5))
ax.barh(d["make"][::-1], d["complaints"][::-1], color="#2ca02c")
ax.set_title("Top 10 makes by number of complaints")
ax.set_xlabel("Complaints (counts follow market size, not defect rate)")
done(fig, "02_top_makes.png", "Q: which brands appear most in complaints?", d)

# 3 + 7 ------------------------------------------------------------ systems (recursive roll-up)
sysd = q("""
WITH RECURSIVE tree AS (
  SELECT component_id, component_id AS root_id, full_path AS system FROM component WHERE parent_id IS NULL
  UNION ALL
  SELECT c.component_id, t.root_id, t.system FROM component c JOIN tree t ON c.parent_id = t.component_id)
SELECT t.system, count(*) AS complaints,
       round(100.0 * count(*) FILTER (WHERE f.fire) / count(*), 2) AS pct_fire,
       sum(f.deaths) AS deaths
FROM complaint f JOIN tree t ON t.component_id = f.component_id
GROUP BY t.system ORDER BY complaints DESC""")
d = sysd.head(10)
fig, ax = plt.subplots(figsize=(9, 5))
ax.barh([s[:45] for s in d["system"]][::-1], d["complaints"][::-1], color="#ff7f0e")
ax.set_title("Top 10 vehicle systems by complaints (recursive component roll-up)")
ax.set_xlabel("Complaints")
done(fig, "03_top_systems.png", "Q: which vehicle systems fail most?", d)

d = sysd[sysd["complaints"] >= 5000].sort_values("pct_fire", ascending=False).head(10)
fig, ax = plt.subplots(figsize=(9, 5))
ax.barh([s[:45] for s in d["system"]][::-1], d["pct_fire"][::-1], color="#d62728")
ax.set_title("Share of complaints that involve a fire (systems with 5,000+ complaints)")
ax.set_xlabel("% of complaints reporting a fire")
done(fig, "07_fire_rate_by_system.png", "Q: which systems are most associated with fires?", d)

# 4 ---------------------------------------------------------------- monthly trend + moving avg
d = q("""WITH m AS (SELECT date_trunc('month', received_date)::date AS month, count(*) AS n
                   FROM complaint WHERE received_date >= DATE '2015-01-01' GROUP BY 1)
         SELECT month, n, avg(n) OVER (ORDER BY month ROWS BETWEEN 11 PRECEDING AND CURRENT ROW) AS moving_avg
         FROM m ORDER BY month""")
fig, ax = plt.subplots(figsize=(10, 4.5))
ax.plot(d["month"], d["n"], alpha=.35, label="Monthly")
ax.plot(d["month"], d["moving_avg"], linewidth=2.2, label="12-month moving average")
ax.axvline(pd.Timestamp("2021-05-17"), color="grey", linestyle="--")
ax.text(pd.Timestamp("2021-06-01"), d["n"].max() * .95, "NHTSA system change\n(May 2021)", fontsize=8, va="top")
ax.set_title("Monthly complaints since 2015"); ax.set_ylabel("Complaints"); ax.legend(); ax.grid(alpha=.3)
done(fig, "04_monthly_trend.png", "Q: what does the recent trend look like?", d.tail(24))

# 5 ---------------------------------------------------------------- data quality after cleaning
d = q("""SELECT count(*) AS total,
                count(*) FILTER (WHERE c.fail_date IS NULL)      AS missing_incident_date,
                count(*) FILTER (WHERE vm.model_year IS NULL)    AS unknown_model_year,
                count(*) FILTER (WHERE c.miles IS NULL)          AS unknown_mileage,
                count(*) FILTER (WHERE c.consumer_state IS NULL) AS unknown_state,
                count(*) FILTER (WHERE c.component_id IS NULL)   AS unknown_component
         FROM complaint c JOIN vehicle_model vm USING (model_id)""")
tot = float(d.loc[0, "total"])
pct = (d.drop(columns="total").iloc[0] / tot * 100).sort_values()
fig, ax = plt.subplots(figsize=(8, 4))
ax.barh([i.replace("_", " ") for i in pct.index], pct.values, color="#9467bd")
for i, v in enumerate(pct.values):
    ax.text(v + .3, i, f"{v:.1f}%", va="center")
ax.set_title("Data quality: share of complaints still missing a value after cleaning")
ax.set_xlabel("% of 2.3M complaints")
done(fig, "05_data_quality.png", "Q: how complete is the data?", pct.reset_index().rename(columns={"index": "field", 0: "pct"}))

# 6 ---------------------------------------------------------------- geography
d = q("""SELECT consumer_state AS state, count(*) AS complaints FROM complaint
         WHERE consumer_state IS NOT NULL GROUP BY 1 ORDER BY 2 DESC LIMIT 15""")
fig, ax = plt.subplots(figsize=(9, 4.5))
ax.bar(d["state"], d["complaints"], color="#17becf")
ax.set_title("Top 15 states by complaints (largest states report the most)")
ax.set_ylabel("Complaints")
done(fig, "06_top_states.png", "Q: where are complaints filed from?", d)

# 8 ---------------------------------------------------------------- complaints vs recalls per model
d = q("""SELECT make_name || ' ' || model_name || ' ' || COALESCE(model_year::text,'') AS vehicle,
                complaints, recall_campaigns
         FROM v_recall_coverage WHERE complaints >= 500 ORDER BY complaints DESC LIMIT 300""")
fig, ax = plt.subplots(figsize=(9, 5))
ax.scatter(d["recall_campaigns"], d["complaints"], alpha=.6, color="#8c564b")
ax.set_yscale("log")
for _, r in d.head(8).iterrows():
    ax.annotate(r["vehicle"][:28], (r["recall_campaigns"], r["complaints"]), fontsize=7, xytext=(4, 3),
                textcoords="offset points")
ax.set_title("Vehicles with 500+ complaints: complaints vs recall campaigns")
ax.set_xlabel("Recall campaigns on that make/model/year"); ax.set_ylabel("Complaints (log scale)")
ax.grid(alpha=.3)
done(fig, "08_complaints_vs_recalls.png", "Q: are heavily complained-about vehicles recalled?", d.head(15))

# 9 ---------------------------------------------------------------- severity over time
d = q("""SELECT EXTRACT(YEAR FROM received_date)::int AS year, sum(deaths) AS deaths, sum(injured) AS injured
         FROM complaint GROUP BY 1 ORDER BY 1""")
fig, ax = plt.subplots(figsize=(9, 4.5))
ax.bar(d["year"] - .2, d["deaths"], width=.4, label="Deaths", color="#d62728")
ax.bar(d["year"] + .2, d["injured"], width=.4, label="Injuries", color="#7f7f7f")
ax.set_yscale("symlog"); ax.legend(); ax.set_title("Deaths and injuries reported in complaints, by year received")
ax.set_ylabel("People (log-style scale)")
done(fig, "09_severity_by_year.png", "Q: how severe are reported incidents over time?", d)

findings.close()
conn.close()
print("done: charts in", os.path.abspath(OUT))
