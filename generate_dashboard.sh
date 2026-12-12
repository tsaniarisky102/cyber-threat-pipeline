#!/usr/bin/env bash
# Generate a static HTML dashboard from two CSV files.
# No Flask, Node.js, JavaScript, or external libraries are required.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LATEST_CRYPTO_CSV="$(find "$ROOT/data/clean" -type f -name "coins_clean.csv" -printf "%T@ %p\n" 2>/dev/null | sort -nr | head -n 1 | cut -d' ' -f2- || true)"
CRYPTO_CSV="${CRYPTO_CSV:-${LATEST_CRYPTO_CSV:-$ROOT/coins_clean.csv}}"
METRICS_CSV="/home/hilbram-sysadmin/wsoj-mini-project/server_stats.csv"
OUT_DIR="$ROOT"

for file in "$CRYPTO_CSV" "$METRICS_CSV"; do
  if [[ ! -r "$file" ]]; then
    printf 'ERROR: CSV tidak ditemukan atau tidak bisa dibaca: %s\n' "$file" >&2
    exit 1
  fi
done

mkdir -p "$OUT_DIR"

# Escape values before inserting CSV fields into HTML.
escape_html() {
  printf '%s' "${1-}" | sed \
    -e 's/\&/\&amp;/g' \
    -e 's/</\&lt;/g' \
    -e 's/>/\&gt;/g' \
    -e 's/"/\&quot;/g' \
    -e "s/'/\&#39;/g"
}

# Indonesian-style thousands separator (.) and decimal separator (,).
format_idr() {
  awk -v value="${1:-0}" -v decimals="${2:-0}" 'BEGIN {
    if (value == "" || value !~ /^-?[0-9]+([.][0-9]+)?$/) value=0
    if (decimals == 2) raw=sprintf("%.2f", value+0); else raw=sprintf("%.0f", value+0)
    split(raw, parts, "."); whole=parts[1]; sign=""
    if (substr(whole,1,1) == "-") { sign="-"; whole=substr(whole,2) }
    grouped=""; while (length(whole) > 3) { grouped="." substr(whole,length(whole)-2) grouped; whole=substr(whole,1,length(whole)-3) }
    grouped=sign whole grouped
    if (decimals == 2) printf "%s,%s", grouped, parts[2]; else printf "%s", grouped
  }'
}

format_mb() {
  awk -v value="${1:-0}" 'BEGIN { if (value == "" || value !~ /^-?[0-9]+([.][0-9]+)?$/) value=0; printf "%.0f", value+0 }'
}

# Calculate overview values directly from the source CSV.
asset_count="$(awk -F, 'NR>1 && NF>=5 && $1!="" {n++} END {print n+0}' "$CRYPTO_CSV")"
market_total="$(awk -F, 'NR>1 && NF>=5 {s+=$5} END {printf "%.0f",s+0}' "$CRYPTO_CSV")"
top_asset="$(awk -F, 'NR>1 && NF>=5 && $5+0>max {max=$5+0; name=$3} END {print name}' "$CRYPTO_CSV")"
[[ -n "$top_asset" ]] || top_asset="—"
top_asset="$(escape_html "$top_asset")"

top_dominance="$(awk -F, -v tot="$market_total" 'NR>1 && NF>=5 && $5+0>max {max=$5+0} END { if (tot+0>0) printf "%.1f", (max/tot)*100; else print "0.0" }' "$CRYPTO_CSV")"
avg_cap="$(awk -F, 'NR>1 && NF>=5 && $1!="" {s+=$5; n++} END { if (n>0) printf "%.0f", s/n; else print "0" }' "$CRYPTO_CSV")"
max_price_raw="$(awk -F, 'NR>1 && NF>=5 && ($4+0>max || !seen) {max=$4+0; seen=1} END { printf "%.2f", max+0 }' "$CRYPTO_CSV")"
max_price_name="$(awk -F, 'NR>1 && NF>=5 && ($4+0>max || !seen) {max=$4+0; name=$3; seen=1} END { print name }' "$CRYPTO_CSV")"
min_price_raw="$(awk -F, 'NR>1 && NF>=5 && ($4+0<min || !seen) {min=$4+0; seen=1} END { printf "%.2f", min+0 }' "$CRYPTO_CSV")"
min_price_name="$(awk -F, 'NR>1 && NF>=5 && ($4+0<min || !seen) {min=$4+0; name=$3; seen=1} END { print name }' "$CRYPTO_CSV")"
[[ -n "$max_price_name" ]] || max_price_name="—"
[[ -n "$min_price_name" ]] || min_price_name="—"
max_price_name="$(escape_html "$max_price_name")"
min_price_name="$(escape_html "$min_price_name")"

# Read latest server sample; metrics CSV is expected to use the header in README.md.
latest_line="$(tail -n 1 "$METRICS_CSV" || true)"
if [[ -n "$latest_line" && "$latest_line" != timestamp,* ]]; then
  IFS=, read -r ts cpu load ram_used ram_total ram_percent temp login_ok login_fail access http2 http4 http5 pipe_ok pipe_fail <<< "$latest_line"
else
  ts="—"; cpu="0"; load="0"; ram_used="0"; ram_total="0"; ram_percent="0"; temp="0"
  login_ok="0"; login_fail="0"; access="0"; http2="0"; http4="0"; http5="0"; pipe_ok="0"; pipe_fail="0"
fi

for v in cpu load ram_used ram_total ram_percent temp login_ok login_fail access http2 http4 http5 pipe_ok pipe_fail; do
  if [[ -z "${!v:-}" ]]; then printf -v "$v" '%s' 0; fi
done

# Aggregate server statistics across all samples in METRICS_CSV.
sample_count="$(awk -F, 'NR>1 && $1!="" && $1!="timestamp" {n++} END {print n+0}' "$METRICS_CSV")"
avg_cpu="$(awk -F, 'NR>1 && $1!="" && $1!="timestamp" {s+=$2; n++} END { if(n>0) printf "%.1f", s/n; else print "0.0" }' "$METRICS_CSV")"
max_cpu="$(awk -F, 'NR>1 && $1!="" && $1!="timestamp" {if($2+0>m || !seen){m=$2+0; seen=1}} END { printf "%.1f", m+0 }' "$METRICS_CSV")"
avg_ram_pct="$(awk -F, 'NR>1 && $1!="" && $1!="timestamp" {s+=$6; n++} END { if(n>0) printf "%.1f", s/n; else print "0.0" }' "$METRICS_CSV")"
max_temp="$(awk -F, 'NR>1 && $1!="" && $1!="timestamp" {if($7+0>m || !seen){m=$7+0; seen=1}} END { printf "%.0f", m+0 }' "$METRICS_CSV")"
auth_rate="$(awk -v ok="$login_ok" -v fail="$login_fail" 'BEGIN { tot=ok+fail; if(tot>0) printf "%.1f%%", (ok/tot)*100; else print "—" }')"
http_ok_rate="$(awk -v h2="$http2" -v h4="$http4" -v h5="$http5" 'BEGIN { tot=h2+h4+h5; if(tot>0) printf "%.1f%%", (h2/tot)*100; else print "—" }')"

cpu_width="$(awk -v n="$cpu" 'BEGIN {if (n<0)n=0; if(n>100)n=100; printf "%.1f",n}')"
ram_width="$(awk -v n="$ram_percent" 'BEGIN {if (n<0)n=0; if(n>100)n=100; printf "%.1f",n}')"
market_total_fmt="$(format_idr "$market_total" 0)"
avg_cap_fmt="$(format_idr "$avg_cap" 0)"
max_price_fmt="$(format_idr "$max_price_raw" 2)"
min_price_fmt="$(format_idr "$min_price_raw" 2)"
ram_used_fmt="$(format_mb "$ram_used")"
ram_total_fmt="$(format_mb "$ram_total")"
built_at="$(date '+%Y-%m-%d %H:%M:%S %Z')"

# Write to a temporary file, then rename. Readers never see a half-written HTML page.
HTML_TMP="$ROOT/index.html.tmp"
{
cat <<HTML_HEAD
<!doctype html>
<html lang="id">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta http-equiv="refresh" content="30">
  <meta name="theme-color" content="#d4cfc0">
  <title>Fieldnote — Crypto &amp; Host Metrics</title>
  <link rel="stylesheet" href="style.css">
  <style>
    :root {
      --bg: #d4cfc0;
      --paper: #fcfaf4;
      --tint: #f2ede0;
      --bar: #e3dccb;
      --border: #7d7767;
      --grid: #c9c1ad;
      --navy: #1b365d;
      --burgundy: #7a2828;
      --forest: #1f5c3a;
      --ochre: #8a5a00;
      --link: #0000cc;
      --visited: #551a8b;
      --ink: #1a1917;
      --muted: #59554b;
      --serif: "Times New Roman", Times, Georgia, serif;
      --sans: Arial, Helvetica, sans-serif;
      --mono: "Courier New", Courier, monospace;
    }
    * { box-sizing: border-box; }
    body { margin: 0; padding: 18px 12px 28px; background: var(--bg); color: var(--ink); font-family: var(--serif); font-size: 15px; line-height: 1.45; }
    a { color: var(--link); text-decoration: underline; }
    a:visited { color: var(--visited); }
    a:active { color: #cc0000; }
    code { padding: 1px 4px; background: var(--tint); border: 1px solid var(--grid); color: var(--burgundy); font: 12px var(--mono); }
    .tab-switch { position: fixed; width: 1px; height: 1px; opacity: 0; pointer-events: none; }
    .page { max-width: 980px; margin: 0 auto; background: var(--paper); border: 1px solid var(--border); border-top: 5px solid var(--navy); }
    .site-header { display: flex; align-items: flex-end; justify-content: space-between; gap: 16px; padding: 16px 20px 14px; background: #f6f2e7; border-bottom: 1px solid var(--border); }
    h1 { margin: 0 0 2px; color: var(--navy); font-family: var(--mono); font-size: 26px; font-weight: 700; line-height: 1.1; }
    .subtitle { margin: 0; color: var(--muted); font-family: var(--mono); font-size: 12px; }
    .header-meta { display: flex; flex-direction: column; align-items: flex-end; gap: 2px; color: var(--burgundy); font: 700 11px var(--mono); white-space: nowrap; }
    .tab-bar { display: flex; gap: 4px; padding: 8px 20px 0; background: var(--bar); border-bottom: 1px solid var(--border); }
    .tab-btn { padding: 6px 14px; background: #d4ccba; color: #2b2924; border: 1px solid var(--border); border-bottom: 0; font-family: var(--sans); font-size: 12px; font-weight: 700; cursor: pointer; }
    .tab-btn:hover { background: #ebe5d5; }
    #tab-overview:checked ~ .page .nav-overview,
    #tab-server:checked ~ .page .nav-server { position: relative; top: 1px; background: var(--paper); color: var(--navy); border-top: 2px solid var(--navy); padding-bottom: 7px; }
    .content { padding: 18px 20px 20px; }
    .view { display: none; }
    #tab-overview:checked ~ .page .view-overview,
    #tab-server:checked ~ .page .view-server { display: block; }
    .section-top { display: flex; align-items: flex-end; justify-content: space-between; gap: 14px; padding-bottom: 12px; margin-bottom: 16px; border-bottom: 1px solid var(--grid); }
    h2 { margin: 0 0 3px; color: var(--navy); font-family: var(--mono); font-size: 20px; font-weight: 700; }
    .section-top p { margin: 0; color: var(--muted); font-family: var(--sans); font-size: 12px; }
    .csv-link { flex: 0 0 auto; font: 700 12px var(--mono); white-space: nowrap; }
    .summary-grid { display: grid; gap: 10px; margin-bottom: 16px; }
    .summary-grid.three { grid-template-columns: repeat(3, minmax(0, 1fr)); }
    .summary-grid.four { grid-template-columns: repeat(4, minmax(0, 1fr)); }
    .stat-card { min-width: 0; border: 1px solid var(--border); background: var(--paper); }
    .stat-label { padding: 4px 9px; background: var(--bar); border-bottom: 1px solid var(--grid); color: var(--navy); font: 700 10px var(--sans); letter-spacing: 0.4px; }
    .stat-card strong { display: block; padding: 8px 9px 2px; color: var(--ink); font-family: var(--serif); font-size: 22px; font-weight: 700; line-height: 1.2; }
    .stat-card strong.large-number { font-family: var(--mono); font-size: 15px; word-break: break-word; }
    .stat-card strong.accent-navy { color: var(--navy); }
    .stat-card strong.accent-forest { color: var(--forest); }
    .stat-card strong.accent-burgundy { color: var(--burgundy); }
    .stat-card .unit { color: var(--muted); font-family: var(--mono); font-size: 11px; font-weight: 400; }
    .stat-card small { display: block; padding: 0 9px 8px; color: var(--muted); font-family: var(--sans); font-size: 11px; }
    h3 { margin: 18px 0 8px; color: var(--burgundy); font-family: var(--serif); font-size: 16px; font-weight: 700; border-bottom: 1px solid var(--grid); padding-bottom: 3px; }
    .table-wrap { overflow-x: auto; border: 1px solid var(--border); }
    table { width: 100%; border-collapse: collapse; min-width: 620px; font-size: 13px; }
    th { padding: 6px 9px; background: var(--bar); color: var(--navy); border-bottom: 1px solid var(--border); border-right: 1px solid var(--grid); text-align: left; font-family: var(--sans); font-size: 11px; font-weight: 700; white-space: nowrap; }
    td { padding: 6px 9px; border-bottom: 1px solid var(--grid); border-right: 1px solid var(--grid); white-space: nowrap; }
    th:last-child, td:last-child { border-right: 0; }
    tbody tr:last-child td { border-bottom: 0; }
    tbody tr:nth-child(even) { background: var(--tint); }
    tbody tr:hover { background: #ebe3cd; }
    .col-num { width: 34px; text-align: center; color: var(--muted); font-family: var(--mono); font-size: 12px; }
    .asset-name { font-weight: 700; color: var(--ink); }
    .mono { font-family: var(--mono); font-size: 12px; }
    .numeric { text-align: right; font-variant-numeric: tabular-nums; }
    .share-val { color: var(--navy); font-weight: 700; }
    .empty-row { padding: 18px; color: var(--muted); text-align: center; font-style: italic; }
    .table-note { display: flex; justify-content: space-between; gap: 12px; padding-top: 6px; color: var(--muted); font: 11px var(--mono); }
    .resource-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
    .panel { border: 1px solid var(--border); padding: 9px 11px 10px; background: var(--paper); }
    .panel-head { display: flex; justify-content: space-between; gap: 10px; margin-bottom: 8px; padding-bottom: 4px; border-bottom: 1px solid var(--grid); font: 700 10px var(--sans); color: var(--navy); }
    .panel-head b { color: var(--burgundy); font-family: var(--mono); }
    .meter { height: 14px; padding: 1px; margin-bottom: 6px; background: var(--tint); border: 1px solid var(--border); }
    .meter i { display: block; height: 100%; background: var(--navy); }
    .panel-note { color: var(--muted); font-family: var(--sans); font-size: 11px; }
    .kv-row { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 8px; }
    .kv-row.two { grid-template-columns: repeat(2, minmax(0, 1fr)); }
    .kv-row div { padding: 5px 7px; background: var(--tint); border: 1px solid var(--grid); }
    .kv-row small { display: block; color: var(--muted); font: 700 9px var(--sans); }
    .kv-row b { font: 700 16px var(--mono); }
    .kv-ok b { color: var(--forest); }
    .kv-warn b { color: var(--ochre); }
    .kv-err b { color: var(--burgundy); }
    .single-val { padding: 5px 7px; background: var(--tint); border: 1px solid var(--grid); }
    .single-val b { color: var(--navy); font: 700 18px var(--mono); }
    .single-val small { color: var(--muted); font: 11px var(--sans); }
    .metrics-table { min-width: 640px; }
    .site-footer { display: flex; justify-content: space-between; gap: 12px; padding: 10px 20px; background: var(--tint); border-top: 1px solid var(--border); color: var(--muted); font: 11px var(--mono); }
    @media (max-width: 780px) {
      .site-header, .section-top { flex-direction: column; align-items: flex-start; }
      .header-meta { align-items: flex-start; }
      .summary-grid.four { grid-template-columns: repeat(2, minmax(0, 1fr)); }
    }
    @media (max-width: 560px) {
      body { padding: 8px 6px 16px; }
      .site-header, .content, .site-footer { padding-left: 12px; padding-right: 12px; }
      .tab-bar { padding-left: 12px; padding-right: 12px; }
      .summary-grid.three, .summary-grid.four, .resource-grid { grid-template-columns: 1fr; }
    }
  </style>
</head>
<body>
  <input class="tab-switch" type="radio" name="page-tab" id="tab-overview" checked>
  <input class="tab-switch" type="radio" name="page-tab" id="tab-server">

  <div class="page" id="top">
    <header class="site-header">
      <div>
        <h1>Crypto Cihuy</h1>
        <p class="subtitle">CryptoCap &amp; Monitoring Server dan Dashboard</p>
      </div>
      <div class="header-meta">
        <span>Built: ${built_at}</span>
      </div>
    </header>

    <nav class="tab-bar" aria-label="Dashboard sections">
      <label for="tab-overview" class="tab-btn nav-overview">Overview</label>
      <label for="tab-server" class="tab-btn nav-server">Server Resources</label>
    </nav>

    <main class="content">
      <section class="view view-overview">
        <div class="section-top">
          <div>
            <h2>Snapshot Mata Uang Kripto</h2>
            <p>Harga dan kapitalisasi pasar</p>
          </div>
          <a class="csv-link" href="coins_clean.csv" download>[ Download coins_clean.csv ]</a>
        </div>

        <div class="summary-grid three">
          <div class="stat-card">
            <div class="stat-label">Mata Uang Kripto yang terlacak</div>
            <strong class="accent-navy">${asset_count}</strong>
            <small>Records in snapshot</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">TOTAL MARKET CAP (IDR)</div>
            <strong class="large-number accent-forest">Rp ${market_total_fmt}</strong>
            <small>Combined market cap</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">LARGEST MARKET CAP</div>
            <strong class="accent-burgundy">${top_asset}</strong>
            <small>Dominasi ${top_dominance}% dari total market cap</small>
          </div>
        </div>

        <h3>Statistik Pasar</h3>
        <div class="summary-grid four">
          <div class="stat-card">
            <div class="stat-label">DOMINASI TOP ASET</div>
            <strong class="accent-navy">${top_dominance}%</strong>
            <small>${top_asset}</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">HARGA TERTINGGI</div>
            <strong class="large-number accent-forest">Rp ${max_price_fmt}</strong>
            <small>${max_price_name}</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">HARGA TERENDAH</div>
            <strong class="large-number">Rp ${min_price_fmt}</strong>
            <small>${min_price_name}</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">RATA-RATA MARKET CAP</div>
            <strong class="large-number">Rp ${avg_cap_fmt}</strong>
            <small>Per aset terlacak</small>
          </div>
        </div>

        <h3>Asset List</h3>
        <div class="table-wrap">
          <table>
            <thead>
              <tr>
                <th class="col-num">#</th>
                <th>Jenis Mata Uang Kripto</th>
                <th>SIMBOL Mata Uang</th>
                <th class="numeric">Harga (IDR)</th>
                <th class="numeric">MARKET CAP (IDR)</th>
                <th class="numeric">SHARE</th>
              </tr>
            </thead>
            <tbody>
HTML_HEAD

crypto_rows=0
while IFS=, read -r id symbol name price cap || [[ -n "${id:-}" ]]; do
  [[ "${id:-}" == "id" || -z "${id:-}" ]] && continue
  name_e="$(escape_html "$name")"; symbol_e="$(escape_html "${symbol^^}")"
  price_fmt="$(format_idr "$price" 2)"; cap_fmt="$(format_idr "$cap" 0)"
  share_pct="$(awk -v c="$cap" -v t="$market_total" 'BEGIN { if (t+0>0) printf "%.1f%%", (c+0)/t*100; else print "0.0%" }')"
  ((crypto_rows+=1))
  printf '<tr><td class="col-num">%d</td><td class="asset-name">%s</td><td class="mono">%s</td><td class="numeric mono">Rp %s</td><td class="numeric mono">Rp %s</td><td class="numeric mono share-val">%s</td></tr>\n' \
    "$crypto_rows" "$name_e" "$symbol_e" "$price_fmt" "$cap_fmt" "$share_pct"
done < "$CRYPTO_CSV"

if (( crypto_rows == 0 )); then
  printf '<tr><td colspan="6" class="empty-row">No crypto rows found in CSV.</td></tr>\n'
fi

cat <<HTML_MID
            </tbody>
          </table>
        </div>
        <div class="table-note">
        </div>
      </section>

      <section class="view view-server">
        <div class="section-top">
          <div>
            <h2>Server Snapshot</h2>
          </div>
          <a class="csv-link" href="server_metrics.csv" download>[ Download server_metrics.csv ]</a>
        </div>

        <div class="summary-grid four">
          <div class="stat-card">
            <div class="stat-label">CPU USAGE</div>
            <strong class="accent-navy">${cpu}%</strong>
            <small>cpu_percent</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">RAM IN USE</div>
            <strong>${ram_used_fmt} <span class="unit">/ ${ram_total_fmt} MB</span></strong>
            <small>${ram_percent}% of total memory</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">LOAD AVERAGE</div>
            <strong>${load}</strong>
            <small>1 minute load</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">TEMPERATURE</div>
            <strong class="accent-burgundy">${temp}<span class="unit">°C</span></strong>
            <small>temp_celsius</small>
          </div>
        </div>

        <h3>Resource Usage (Latest Row)</h3>
        <div class="resource-grid">
          <div class="panel">
            <div class="panel-head"><span>CPU UTILIZATION</span><b>${cpu}%</b></div>
            <div class="meter"><i style="width:${cpu_width}%"></i></div>
            <div class="panel-note">Bar dibatasi 100%; angka asli tetap ditampilkan.</div>
          </div>

          <div class="panel">
            <div class="panel-head"><span>MEMORY UTILIZATION</span><b>${ram_percent}%</b></div>
            <div class="meter"><i style="width:${ram_width}%"></i></div>
            <div class="panel-note">${ram_used_fmt} MB used dari ${ram_total_fmt} MB.</div>
          </div>

          <div class="panel">
            <div class="panel-head"><span>HTTP RESPONSE CODES</span><b>ACCESS LOG</b></div>
            <div class="kv-row">
              <div class="kv-ok"><small>2XX</small><b>${http2}</b></div>
              <div class="kv-warn"><small>4XX</small><b>${http4}</b></div>
              <div class="kv-err"><small>5XX</small><b>${http5}</b></div>
            </div>
          </div>

          <div class="panel">
            <div class="panel-head"><span>LOGIN ACTIVITY</span><b>AUTH LOG</b></div>
            <div class="kv-row two">
              <div class="kv-ok"><small>SUCCESS</small><b>${login_ok}</b></div>
              <div class="kv-err"><small>FAILED</small><b>${login_fail}</b></div>
            </div>
          </div>

          <div class="panel">
            <div class="panel-head"><span>REQUEST ACTIVITY</span><b>WEB ACCESS</b></div>
            <div class="single-val"><b>${access}</b> <small>total access</small></div>
          </div>

          <div class="panel">
            <div class="panel-head"><span>PIPELINE RUNS</span><b>LAST SAMPLE</b></div>
            <div class="kv-row two">
              <div class="kv-ok"><small>SUCCESS</small><b>${pipe_ok}</b></div>
              <div class="kv-err"><small>FAILED</small><b>${pipe_fail}</b></div>
            </div>
          </div>
        </div>

        <h3>Statistik Log Server</h3>
        <div class="summary-grid four">
          <div class="stat-card">
            <div class="stat-label">TOTAL SAMPEL</div>
            <strong class="accent-navy">${sample_count}</strong>
            <small>Baris log tercatat</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">CPU RATA-RATA / MAKS</div>
            <strong>${avg_cpu}% <span class="unit">/ ${max_cpu}%</span></strong>
            <small>Sepanjang log</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">RAM RATA-RATA / SUHU MAKS</div>
            <strong>${avg_ram_pct}% <span class="unit">/ ${max_temp}°C</span></strong>
            <small>Sepanjang log</small>
          </div>
          <div class="stat-card">
            <div class="stat-label">LOGIN OK / HTTP 2XX</div>
            <strong class="large-number accent-forest">${auth_rate} / ${http_ok_rate}</strong>
            <small>Rasio sukses sampel terakhir</small>
          </div>
        </div>

        <h3>Recent Measurements</h3>
        <div class="table-wrap">
          <table class="metrics-table">
            <thead>
              <tr>
                <th>TIMESTAMP</th>
                <th class="numeric">CPU</th>
                <th class="numeric">RAM</th>
                <th class="numeric">TEMP</th>
                <th class="numeric">ACCESS</th>
                <th class="numeric">PIPELINE</th>
              </tr>
            </thead>
            <tbody>
HTML_MID

metric_rows=0
# Latest records first, keeping the header out of the table.
while IFS=, read -r ts_row cpu_row load_row used_row total_row pct_row temp_row ok_row fail_row access_row h2_row h4_row h5_row ps_row pf_row; do
  [[ "${ts_row:-}" == "timestamp" || -z "${ts_row:-}" ]] && continue
  ts_e="$(escape_html "$ts_row")"
  printf '<tr><td class="mono">%s</td><td class="numeric mono">%s%%</td><td class="numeric mono">%s / %s MB</td><td class="numeric mono">%s°C</td><td class="numeric mono">%s</td><td class="numeric mono">%s / %s</td></tr>\n' \
    "$ts_e" "$(escape_html "$cpu_row")" "$(format_mb "$used_row")" "$(format_mb "$total_row")" \
    "$(escape_html "$temp_row")" "$(escape_html "$access_row")" "$(escape_html "$ps_row")" "$(escape_html "$pf_row")"
  ((metric_rows+=1))
done < <(tail -n 10 "$METRICS_CSV" | tac)
if (( metric_rows == 0 )); then
  printf '<tr><td colspan="6" class="empty-row">No server measurements found in CSV.</td></tr>\n'
fi

cat <<HTML_END
            </tbody>
          </table>
        </div>
        <div class="table-note">
          <span>Latest timestamp: $(escape_html "$ts")</span>
          <span>${metric_rows} records shown</span>
        </div>
      </section>
    </main>

    <footer class="site-footer">
      <span>Crypto Cihuy · Static CSV Dashboard</span>
      <a href="#top">Back to top</a>
    </footer>
  </div>
</body>
</html>
HTML_END
} > "$HTML_TMP"

mv -f "$HTML_TMP" "$ROOT/index.html"

printf 'Dashboard generated: %s/index.html\n' "$ROOT"
printf 'Crypto rows: %s | Server metrics rows: %s\n' "$asset_count" "$(awk 'END {print (NR>0?NR-1:0)}' "$METRICS_CSV")"

sudo cp "$ROOT/index.html" /var/www/html/index.html
sudo cp "$CRYPTO_CSV" /var/www/html/coins_clean.csv
sudo cp "$METRICS_CSV" /var/www/html/server_metrics.csv
