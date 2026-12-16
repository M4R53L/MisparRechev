#!/usr/bin/env python3
"""Build the bundled WLTP electric-range table (ElectricRanges.json).

Source: the European Environment Agency's per-registration monitoring data
("Monitoring of CO2 emissions from passenger cars", Regulation 2019/631),
the same data the app queries live through DiscoData. Bundling an aggregated
copy makes the range instant, offline, and immune to EEA outages; the live
query stays as a fallback for models missing here.

Input modes (stdlib only, no pip installs):

  # 1. Server-side aggregation through DiscoData (small downloads):
  python3 scripts/build_electric_ranges.py discodata

  # 2. Bulk files downloaded from the EEA datahub (.csv or .zip, any year mix).
  #    The year comes from the file's year column, or FILE:YEAR when absent:
  python3 scripts/build_electric_ranges.py csv co2cars_2024.zip co2cars_2025.csv:2025

  # 3. The UK VCA's yearly "car fuel data" guides (downloaded automatically,
  #    ~100 KB a year). Official WLTP figures per model variant, published
  #    under the Open Government Licence. Covers the European makes but few
  #    Chinese ones, and has no registration counts:
  python3 scripts/build_electric_ranges.py vca

  # 4. The Dutch RDW's open vehicle register (opendata.rdw.nl, free, no key):
  #    every Dutch-registered car with its WLTP range, so it is the same
  #    kind of data as the EEA's for one member state, with a dependable
  #    API. Covers the Chinese makes that dominate Israel's EV fleet.
  #    Downloads ~4M small rows; takes several minutes:
  python3 scripts/build_electric_ranges.py --with-vca rdw

  # --with-vca adds the VCA as a gap filler: it only supplies the
  # (model, kind, year) groups the registration data lacks.
  # --with-rdw adds the RDW registrations to an EEA mode. Everything at once:
  python3 scripts/build_electric_ranges.py --with-rdw --with-vca discodata

Output (default Sources/MisparRechev/Resources/ElectricRanges.json):

  {"version": 1, "generated": "...", "years": [2021, 2025],
   "models": {"MODEL Y": {"B": {"2024": [[ep_kw, range_km, count, gross_kg], ...]}}}}

  - key: commercial name (Cn) normalized exactly like the app normalizes
    `kinuy_mishari` (uppercase, diacritics folded, [A-Z0-9 ./+-], spaces
    collapsed), so the app's substring match behaves like the old SQL LIKE.
  - "B" battery-electric (Ft = electric), "P" plug-in hybrid (Fm = P):
    WLTP figures. Another test cycle's are keyed "B:NEDC" / "P:NEDC" (the
    RDW's pre-WLTP cars, 2012-2020) or "B:EPA"; the app shows the standard
    beside the number and prefers WLTP within a year.
  - rows: motor power in kW (null when unreported), WLTP range in km, and
    the registration count; the app picks the most-registered value, using
    the weight and the power to separate versions (ElectricRange.resolve).
  - gross_kg: maximum permitted mass, from the RDW only (left out elsewhere).
    It equals the Israeli registry's `mishkal_kolel` to the kilogram, so it
    tells apart batteries and drives that share a name and a motor.

Re-run once a year when the EEA publishes a new year, then commit the JSON.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
import datetime as dt
import http.cookiejar
import io
import json
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from collections import defaultdict
from pathlib import Path

DEFAULT_OUT = Path(__file__).resolve().parent.parent / "Sources/MisparRechev/Resources/ElectricRanges.json"

# Plausible ranges (km) by kind letter; must match ElectricRange.pick in the app.
PLAUSIBLE = {"B": (80, 800), "P": (15, 200)}
MIN_YEAR = 2021  # Zr (electric range) is populated from the WLTP era on.
RDW_MIN_YEAR = 2012  # the RDW also has the NEDC figures of earlier cars
OVERRIDES = Path(__file__).resolve().parent / "electric_range_overrides.json"
MAX_ROWS_PER_GROUP = 40
MIN_ROW_COUNT = 2  # drop one-off typos, unless a group has nothing else
MAX_ROWS_PER_FILL_GROUP = 40  # VCA groups: one row per variant, all count

EEA_SOURCE = "EEA, Monitoring of CO2 emissions from passenger cars (Regulation (EU) 2019/631)"
VCA_SOURCE = ("UK Vehicle Certification Agency, car fuel and emissions data "
              "(Open Government Licence v3.0)")
VCA_SITE = "https://carfueldata.vehicle-certification-agency.gov.uk"
RDW_SOURCE = "RDW (Netherlands Vehicle Authority) open data, opendata.rdw.nl (CC0)"
RDW_VEHICLES = "https://opendata.rdw.nl/resource/m9d7-ebf2.csv"  # plate, name, date
RDW_FUEL = "https://opendata.rdw.nl/resource/8ys7-d773.csv"      # plate, range, power
RDW_PAGE = 50000

# DiscoData tables by registration year. 2023+ names embed a data-format
# version and change when the EEA republishes: update here and in
# ElectricRange.tableName (app) together.
DISCODATA_TABLES = {
    2021: "[CO2Emission].[latest].[co2cars]",
    2022: "[CO2Emission].[latest].[co2cars]",
    2023: "[CO2Emission].[latest].[co2cars_2023Fv28]",
    2024: "[CO2Emission].[latest].[co2cars_2024Pv29]",
    2025: "[CO2Emission].[latest].[co2cars_2025Pv31]",
}
CONSOLIDATED = "[CO2Emission].[latest].[co2cars]"
DISCODATA_URL = "https://discodata.eea.europa.eu/sql"
PAGE_SIZE = 10000

_ALLOWED = set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ./+-")


def normalize_name(raw: str | None) -> str | None:
    """Mirror of ElectricRange.queryName (Swift), plus diacritic folding."""
    if not raw:
        return None
    folded = unicodedata.normalize("NFKD", raw)
    folded = "".join(c for c in folded if not unicodedata.combining(c)).upper()
    kept = "".join(c for c in folded if c in _ALLOWED)
    collapsed = " ".join(kept.split())
    return collapsed if len(collapsed) >= 2 else None


def to_float(value) -> float | None:
    if value is None:
        return None
    if isinstance(value, (int, float)):
        return float(value)
    text = str(value).strip().replace(",", ".")
    if not text:
        return None
    try:
        return float(text)
    except ValueError:
        return None


def classify(ft: str | None, fm: str | None) -> str | None:
    if (ft or "").strip().upper() == "ELECTRIC":
        return "B"
    if (fm or "").strip().upper() == "P":
        return "P"
    return None


def _row(ep, zr, kg, n) -> list:
    return [ep, zr, n] if kg is None else [ep, zr, n, kg]


class Accumulator:
    """(name, kind, year) -> (ep_kw, range_km, gross_kg) -> registrations."""

    def __init__(self) -> None:
        self.groups: dict[tuple[str, str, int], dict[tuple[int | None, int, int | None], int]] = \
            defaultdict(lambda: defaultdict(int))
        self.rows_seen = 0
        self.rows_kept = 0
        self.sources: list[str] = []
        self.filled_groups = 0

    def add(self, cn, kind, year, ep, zr, n=1, kg=None) -> None:
        self.rows_seen += n
        name = normalize_name(cn)
        zr_f = to_float(zr)
        if not name or kind[:1] not in PLAUSIBLE or zr_f is None or year is None:
            return
        if year < RDW_MIN_YEAR:
            return
        lo, hi = PLAUSIBLE[kind[:1]]
        if not lo <= zr_f <= hi:
            return
        ep_f = to_float(ep)
        ep_key = int(round(ep_f)) if ep_f and ep_f > 0 else None
        kg_f = to_float(kg)
        kg_key = int(round(kg_f)) if kg_f and kg_f > 0 else None
        self.groups[(name, kind, int(year))][(ep_key, int(round(zr_f)), kg_key)] += int(n)
        self.rows_kept += n

    def table(self, fill: "Accumulator | None" = None) -> dict:
        """`fill` (the VCA) supplies only the groups this accumulator lacks.
        Its counts are variant counts, not registrations, so every row is
        kept: there are no one-off typos to drop."""
        models: dict = {}
        years: set[int] = set()
        for (name, kind, year), cells in self.groups.items():
            total = sum(cells.values())
            if ":" in kind:
                # An older standard's figure where WLTP covers more cars.
                if sum(self.groups.get((name, kind[0], year), {}).values()) >= total:
                    continue
            else:
                # A few pre-WLTP cars carry their NEDC figure in the WLTP
                # column; the NEDC group is the truth when it is the larger.
                nedc = sum(self.groups.get((name, kind + ":NEDC", year), {}).values())
                if nedc > total or (year < 2018 and total < 5):
                    continue
            ranked = sorted(cells.items(), key=lambda kv: (-kv[1], kv[0][1]))
            kept = [r for r in ranked if r[1] >= MIN_ROW_COUNT] or ranked[:1]
            rows = [_row(*cell, n) for cell, n in kept[:MAX_ROWS_PER_GROUP]]
            models.setdefault(name, {}).setdefault(kind, {})[str(year)] = rows
            years.add(year)
        filled = 0
        for (name, kind, year), cells in (fill.groups if fill else {}).items():
            if (name, kind, year) in self.groups:
                continue
            ranked = sorted(cells.items(), key=lambda kv: (-kv[1], kv[0][1]))
            rows = [_row(*cell, n) for cell, n in ranked[:MAX_ROWS_PER_FILL_GROUP]]
            models.setdefault(name, {}).setdefault(kind, {})[str(year)] = rows
            years.add(year)
            filled += 1
        self.filled_groups = filled
        sources = self.sources + ([VCA_SOURCE] if filled else [])
        return {
            "version": 1,
            "source": "; ".join(sources),
            "generated": dt.date.today().isoformat(),
            "years": [min(years), max(years)] if years else [],
            "models": {k: models[k] for k in sorted(models)},
        }


# MARK: - CSV mode

def _header_index(header: list[str]) -> dict[str, int]:
    """Map logical columns to indexes, tolerant of the EEA's header variants
    ("ep (KW)" / "Ep (KW)", "Electric range (km)" / "Zr", "year" / "Year")."""
    norm = [re.sub(r"\s+", "", h).lower().lstrip("﻿") for h in header]
    wanted = {
        "cn": ["cn"],
        "ep": ["ep(kw)"],
        "zr": ["electricrange(km)", "zr"],
        "ft": ["ft"],
        "fm": ["fm"],
        "year": ["year"],
    }
    found = {}
    for key, options in wanted.items():
        for opt in options:
            if opt in norm:
                found[key] = norm.index(opt)
                break
    missing = [k for k in ("cn", "zr", "ft") if k not in found]
    if missing:
        raise SystemExit(f"CSV header lacks {missing}; header was: {header[:45]}")
    return found


def _iter_text_streams(path: Path):
    if path.suffix.lower() == ".zip":
        with zipfile.ZipFile(path) as zf:
            for member in zf.namelist():
                if member.lower().endswith((".csv", ".txt")):
                    with zf.open(member) as raw:
                        yield member, io.TextIOWrapper(raw, encoding="utf-8-sig", errors="replace", newline="")
    else:
        with open(path, encoding="utf-8-sig", errors="replace", newline="") as fh:
            yield path.name, fh


def ingest_csv(spec: str, acc: Accumulator) -> None:
    path_text, _, year_text = spec.partition(":") if not Path(spec).exists() else (spec, "", "")
    path = Path(path_text)
    forced_year = int(year_text) if year_text else None
    for member, stream in _iter_text_streams(path):
        first = stream.readline()
        delimiter = max([",", "\t", ";"], key=first.count)
        header = next(csv.reader([first], delimiter=delimiter))
        idx = _header_index(header)
        if "year" not in idx and forced_year is None:
            raise SystemExit(f"{member}: no year column; pass it as {path}:YEAR")
        reader = csv.reader(stream, delimiter=delimiter)
        count = 0
        for row in reader:
            count += 1
            if len(row) <= max(idx.values()):
                continue
            kind = classify(row[idx["ft"]], row[idx["fm"]] if "fm" in idx else None)
            if kind is None:
                continue
            year = forced_year or int(to_float(row[idx["year"]]) or 0) or None
            acc.add(row[idx["cn"]], kind, year,
                    row[idx["ep"]] if "ep" in idx else None, row[idx["zr"]])
            if count % 2_000_000 == 0:
                print(f"  {member}: {count:,} rows", file=sys.stderr)
        print(f"{member}: {count:,} rows read", file=sys.stderr)


# MARK: - DiscoData mode

def _discodata_sql(table: str, kind: str, year: int) -> str:
    # Firewall-safe shape (see ElectricRange.queryURL in the app): every
    # column bracketed, no ORDER BY. Grouping happens server-side.
    sql = (f"SELECT [Cn] AS cn, [Ep (KW)] AS ep, [Zr] AS zr, COUNT(*) AS n FROM {table}"
           " WHERE [Zr] IS NOT NULL")
    sql += " AND UPPER([Ft]) = 'ELECTRIC'" if kind == "B" else " AND UPPER([Fm]) = 'P'"
    if table == CONSOLIDATED:
        sql += f" AND [Year] = {year}"
    return sql + " GROUP BY [Cn], [Ep (KW)], [Zr]"


def _fetch_json(url: str, attempts: int = 3) -> dict:
    for attempt in range(1, attempts + 1):
        try:
            req = urllib.request.Request(url, headers={"Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=120) as resp:
                return json.load(resp)
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as err:
            status = getattr(err, "code", None)
            if status == 403:
                raise SystemExit("HTTP 403: the EEA firewall rejected the query shape") from err
            if attempt == attempts:
                raise SystemExit(f"DiscoData unavailable ({err}); retry later or use csv mode") from err
            time.sleep(5 * attempt)
    raise AssertionError


def ingest_discodata(years: list[int], acc: Accumulator) -> None:
    for year in years:
        table = DISCODATA_TABLES.get(year)
        if not table:
            print(f"{year}: no known DiscoData table, skipped", file=sys.stderr)
            continue
        for kind in ("B", "P"):
            sql = _discodata_sql(table, kind, year)
            seen: set[tuple] = set()
            page = 1
            while True:
                query = urllib.parse.urlencode({"query": sql, "p": page, "nrOfHits": PAGE_SIZE})
                rows = _fetch_json(f"{DISCODATA_URL}?{query}").get("results") or []
                fresh = 0
                for r in rows:
                    key = (r.get("cn"), r.get("ep"), r.get("zr"))
                    if key in seen:
                        continue
                    seen.add(key)
                    fresh += 1
                    acc.add(r.get("cn"), kind, year, r.get("ep"), r.get("zr"), int(r.get("n") or 0))
                if len(rows) < PAGE_SIZE or fresh == 0:
                    break
                page += 1
            print(f"{year} {kind}: {len(seen):,} groups in {page} page(s)", file=sys.stderr)


# MARK: - RDW mode

def _rdw_pages(url: str, select: str, where: str):
    """Keyset-paged CSV rows ordered by plate (deep $offset paging is slow)."""
    last = ""
    while True:
        query = urllib.parse.urlencode({
            "$select": select,
            "$where": f"({where}) AND kenteken > '{last}'",
            "$order": "kenteken",
            "$limit": RDW_PAGE,
        })
        for attempt in range(1, 6):
            try:
                with urllib.request.urlopen(f"{url}?{query}", timeout=300) as resp:
                    text = resp.read().decode("utf-8")
                break
            except (urllib.error.URLError, TimeoutError, ConnectionError) as err:
                if attempt == 5:
                    raise SystemExit(f"RDW unavailable ({err})") from err
                time.sleep(10 * attempt)
        rows = list(csv.reader(io.StringIO(text, newline="")))[1:]
        yield from rows
        if len(rows) < RDW_PAGE:
            return
        last = rows[-1][0]


def ingest_rdw(years: list[int], acc: Accumulator) -> None:
    """Two datasets joined on the plate: the fuel table has the WLTP range
    (`actie_radius_enkel_elektrisch_wltp` for battery cars,
    `actie_radius_extern_opladen_wltp` for plug-ins), the NEDC range of
    pre-WLTP cars (`actieradius` / `actieradius_extern_oplaadbaar`) and the
    electric motor power; the vehicle table has the commercial name,
    gross weight and first-registration date. Neither can be filtered by the other
    server-side, so the chargeable rows are fetched first and the vehicle
    table is streamed against them."""
    ranges: dict[str, tuple[str, str, str]] = {}
    for plate, bev, phev, bev_nedc, phev_nedc, kw in _rdw_pages(
            RDW_FUEL,
            "kenteken,actie_radius_enkel_elektrisch_wltp,"
            "actie_radius_extern_opladen_wltp,actieradius,"
            "actieradius_extern_oplaadbaar,netto_max_vermogen_elektrisch",
            "actie_radius_enkel_elektrisch_wltp IS NOT NULL"
            " OR actie_radius_extern_opladen_wltp IS NOT NULL"
            " OR actieradius IS NOT NULL"
            " OR actieradius_extern_oplaadbaar IS NOT NULL"):
        if bev:
            ranges[plate] = ("B", bev, kw)
        elif phev:
            ranges[plate] = ("P", phev, kw)
        elif phev_nedc:
            ranges[plate] = ("P:NEDC", phev_nedc, kw)
        else:
            ranges[plate] = ("B:NEDC", bev_nedc, kw)
        if len(ranges) % 250_000 == 0:
            print(f"  RDW fuel rows: {len(ranges):,}", file=sys.stderr)
    print(f"RDW: {len(ranges):,} chargeable vehicles with a range", file=sys.stderr)

    def one_year(year: int) -> list[tuple]:
        found = []
        for plate, name, kg in _rdw_pages(
                RDW_VEHICLES, "kenteken,handelsbenaming,toegestane_maximum_massa_voertuig",
                f"datum_eerste_toelating between {year}0101 and {year}1231"
                " AND voertuigsoort = 'Personenauto'"):
            hit = ranges.get(plate)
            if hit:
                found.append((name, hit[0], year, hit[2], hit[1], kg))
        print(f"RDW {year}: {len(found):,} matched", file=sys.stderr)
        return found

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        for found in pool.map(one_year, years):
            for name, kind, year, kw, km, kg in found:
                acc.add(name, kind, year, kw, km, kg=kg)
    acc.sources.append(RDW_SOURCE)


# MARK: - Overrides

def apply_overrides(table: dict, path: Path) -> int:
    """Hand-maintained additions for the Israeli fleet (the file documents
    itself): `aliases` give a registry spelling the rows of a model the
    sources name differently; `models` hold figures researched from the
    importers for cars the European sources don't have. Both only add
    entries that are absent, never replace sourced data."""
    if not path.exists():
        return 0
    overrides = json.loads(path.read_text(encoding="utf-8"))
    models = table["models"]
    applied = 0
    for alias, target in overrides.get("aliases", {}).items():
        alias, target = normalize_name(alias), normalize_name(target)
        if target not in models:
            print(f"override alias {alias}: no model {target}", file=sys.stderr)
        elif alias not in models:
            models[alias] = models[target]
            applied += 1
    for entry in overrides.get("models", []):
        name = normalize_name(entry["name"])
        first, last = entry["years"]
        rows = [[kw, km, 1] for kw, km in entry["rows"]]
        for year in range(first, last + 1):
            group = models.setdefault(name, {}).setdefault(entry["kind"], {})
            if str(year) not in group:
                group[str(year)] = rows
                applied += 1
    if overrides.get("models"):
        table["source"] += "; importer-published figures (scripts/electric_range_overrides.json)"
    table["models"] = {k: models[k] for k in sorted(models)}
    return applied


# MARK: - VCA mode

def _vca_opener() -> urllib.request.OpenerDirector:
    # The site redirects cookieless clients to its home page, so the opener
    # keeps a cookie jar and visits the home page first.
    opener = urllib.request.build_opener(
        urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
    opener.addheaders = [("User-Agent", "Mozilla/5.0")]
    opener.open(VCA_SITE + "/", timeout=60).read()
    return opener


def _vca_zip(opener, year: int) -> bytes | None:
    page = opener.open(f"{VCA_SITE}/downloads/download.aspx?rg={year}", timeout=60)
    html = page.read().decode("utf-8", errors="replace")
    link = re.search(r'href="(/additional/[^"]+\.zip)"', html)
    if not link:
        return None
    return opener.open(VCA_SITE + link.group(1), timeout=120).read()


def _vca_rows(data: bytes):
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        for member in zf.namelist():
            if not member.lower().endswith(".csv"):
                continue
            raw = zf.read(member)
            try:
                text = raw.decode("utf-8-sig")
            except UnicodeDecodeError:
                text = raw.decode("cp1252")
            reader = csv.reader(io.StringIO(text, newline=""))
            header = [h.strip() for h in next(reader)]
            for row in reader:
                yield dict(zip(header, row))


def _vca_power_kw(row: dict) -> float | None:
    """Motor power in kW. The 2024 guide has its PS and kW columns swapped,
    so when both are present and related by the PS/kW factor, the smaller
    one is the kW figure; an unrelated pair is dropped."""
    kw = to_float(row.get("Engine Power (Kw)")) or 0
    ps = to_float(row.get("Engine Power (PS)")) or 0
    if kw > 0 and ps > 0:
        low, high = sorted((kw, ps))
        return low if 0.70 <= low / high <= 0.77 else None
    return kw if kw > 0 else None


def ingest_vca(years: list[int], acc: Accumulator) -> None:
    """One count per listed variant. Columns (stable 2020-2025): `Model`,
    `Powertrain`, `Engine Power (Kw)`/`(PS)`, `Maximum range (Km)` (the WLTP range
    of a battery car; for plug-ins it is something else and is ignored) and
    `Equivalent All Electric Range KM` (the plug-in's electric range)."""
    opener = _vca_opener()
    for year in years:
        data = _vca_zip(opener, year)
        if data is None:
            print(f"VCA {year}: no guide published, skipped", file=sys.stderr)
            continue
        before = acc.rows_kept
        for row in _vca_rows(data):
            powertrain = (row.get("Powertrain") or "").upper()
            if "BEV" in powertrain:
                kind, km = "B", row.get("Maximum range (Km)")
            elif "PHEV" in powertrain or "REEV" in powertrain:
                kind, km = "P", row.get("Equivalent All Electric Range KM")
            else:
                continue
            acc.add(row.get("Model"), kind, year, _vca_power_kw(row), km)
        print(f"VCA {year}: {acc.rows_kept - before:,} variants kept", file=sys.stderr)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    this_year = dt.date.today().year
    parser.add_argument("--with-vca", action="store_true",
                        help="fill groups the registration data lacks from the UK VCA guides")
    parser.add_argument("--with-rdw", action="store_true",
                        help="add the Dutch RDW registrations to an EEA mode")
    parser.add_argument("--vca-years", type=int, nargs="+",
                        default=list(range(MIN_YEAR, this_year + 1)))
    sub = parser.add_subparsers(dest="mode", required=True)
    disco = sub.add_parser("discodata", help="aggregate server-side via DiscoData")
    disco.add_argument("--years", type=int, nargs="+", default=sorted(DISCODATA_TABLES))
    files = sub.add_parser("csv", help="read EEA bulk .csv/.zip files")
    files.add_argument("files", nargs="+", help="path[.csv|.zip], or path:YEAR when the file has no year column")
    rdw = sub.add_parser("rdw", help="Dutch RDW open vehicle register")
    rdw.add_argument("--years", type=int, nargs="+",
                     default=list(range(RDW_MIN_YEAR, this_year + 1)))
    sub.add_parser("vca", help="UK VCA guides only (no registration data)")
    args = parser.parse_args()

    acc = Accumulator()
    vca = Accumulator() if args.with_vca or args.mode == "vca" else None
    if args.mode == "discodata":
        ingest_discodata(args.years, acc)
        acc.sources.append(EEA_SOURCE)
    elif args.mode == "csv":
        for spec in args.files:
            ingest_csv(spec, acc)
        acc.sources.append(EEA_SOURCE)
    if args.mode == "rdw" or args.with_rdw:
        ingest_rdw(args.years if args.mode == "rdw" else list(range(RDW_MIN_YEAR, this_year + 1)), acc)
    if vca is not None:
        ingest_vca(args.vca_years, vca)

    table = acc.table(fill=vca)
    applied = apply_overrides(table, OVERRIDES)
    if not table["models"]:
        raise SystemExit("no electric/plug-in rows found; table not written")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(table, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    size_kb = args.out.stat().st_size / 1024
    print(f"wrote {args.out} ({size_kb:,.0f} KB): {len(table['models']):,} models, "
          f"years {table['years']}, {acc.rows_kept:,}/{acc.rows_seen:,} registrations kept, "
          f"{acc.filled_groups:,} groups from the VCA, {applied:,} override entries", file=sys.stderr)


if __name__ == "__main__":
    main()
