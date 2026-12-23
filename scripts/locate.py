#!/usr/bin/env python3
"""Find coordinates for every crawl location, so the phone's GPS can follow the crawl.

Usage: locate.py <private repo folder> <out.tsv>     (reads PINCODES from the environment)
Writes one line per location: name, latitude, longitude, problem. A location with a problem has
no coordinates and must not be crawled. Prints counts only, because this repo's logs are public.

Fixed coordinates in the private repo's config/coordinates.csv (location,latitude,longitude)
win over the OpenStreetMap lookup.
"""
import csv, json, os, re, sys, time, urllib.parse, urllib.request

URL = "https://nominatim.openstreetmap.org/search?"


def fixed(repo):
    try:
        with open(os.path.join(repo, "config", "coordinates.csv"), newline="", encoding="utf-8") as f:
            return {r[0].strip().lower(): (float(r[1]), float(r[2])) for r in csv.reader(f)
                    if len(r) >= 3 and re.match(r"\s*-?\d", r[1])}
    except FileNotFoundError:
        return {}


def lookup(name):
    pin = name if re.fullmatch(r"\d{6}", name) else None
    query = {"format": "jsonv2", "limit": 1, "addressdetails": 1, "countrycodes": "in"}
    query.update({"postalcode": pin} if pin else {"q": name})
    for attempt in range(4):
        time.sleep(1.2 + 4 * attempt)  # the service allows one request a second
        try:
            req = urllib.request.Request(URL + urllib.parse.urlencode(query), headers={"User-Agent": "crawl-locator/1.0"})
            with urllib.request.urlopen(req, timeout=30) as r:
                hits = json.load(r)
        except (OSError, ValueError):
            continue
        if not hits or (pin and hits[0].get("address", {}).get("postcode", "").replace(" ", "") != pin):
            return None, "No coordinates found for this location"
        return (float(hits[0]["lat"]), float(hits[0]["lon"])), ""
    return None, "Coordinate lookup did not answer"


def main():
    known = fixed(sys.argv[1])
    names = [n.strip() for n in re.split(r"[,\n;]", os.environ["PINCODES"]) if n.strip()]
    good = 0
    with open(sys.argv[2], "w", encoding="utf-8") as out:
        for name in dict.fromkeys(names):
            spot, problem = (known[name.lower()], "") if name.lower() in known else lookup(name)
            good += spot is not None
            # "-" keeps empty columns from collapsing when the shell reads the line.
            lat, lon = (f"{spot[0]:.6f}", f"{spot[1]:.6f}") if spot else ("-", "-")
            out.write("\t".join([name, lat, lon, problem or "-"]) + "\n")
    print(f"Coordinates found for {good} of {len(set(names))} locations.")
    if not good:
        sys.exit("::error::No location has coordinates; nothing to crawl.")


main()
