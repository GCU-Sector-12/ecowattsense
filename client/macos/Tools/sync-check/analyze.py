"""Compares the SMC power keys with powermetrics. Usage: analyze.py smc.csv pm.csv

It replays the rule of TickAligner (a new tick is a change of PSTR) and asks which
time shift makes "whole Mac minus CPU, GPU and Neural Engine" steadiest. The best
shift is the value for TickAligner.latency in Sources/EcoWattSenseCore/TickAligner.swift.
"""
import csv
import statistics
import sys

ARRIVAL_DELAY = 0.03  # powermetrics prints a sample right after its interval ends


def load(smc_path, pm_path):
    smc = [
        (float(r["epoch"]), float(r["pstr"]))
        for r in csv.DictReader(open(smc_path))
        if r["pstr"] != "nan"
    ]
    chips = []
    for r in csv.DictReader(open(pm_path)):
        seconds = int(r["elapsed_ns"]) / 1e9
        watts = (int(r["cpu_mj"]) + int(r["gpu_mj"]) + int(r["ane_mj"])) / 1000 / seconds
        end = float(r["recv_epoch"]) - ARRIVAL_DELAY
        chips.append((end - seconds / 2, watts))  # middle of the interval, watts
    return smc, chips


def aligned_readings(smc):
    """(date of the poll before the new tick, new PSTR)"""
    return [(smc[i - 1][0], smc[i][1]) for i in range(1, len(smc)) if smc[i][1] != smc[i - 1][1]]


def rest_spread(readings, chips, shift):
    rest = []
    for middle, watts in chips:
        date, pstr = min(readings, key=lambda reading: abs(reading[0] - (middle + shift)))
        if abs(date - (middle + shift)) < 0.6:
            rest.append(pstr - watts)
    return statistics.stdev(rest), len(rest)


def main():
    smc, chips = load(sys.argv[1], sys.argv[2])
    readings = aligned_readings(smc)
    ticks = [b[0] - a[0] for a, b in zip(readings, readings[1:])]
    print(f"{len(smc)} SMC polls, {len(readings)} ticks (median {statistics.median(ticks):.3f} s), {len(chips)} powermetrics samples")

    shifts = [x / 20 for x in range(0, 81)]
    spread = {shift: rest_spread(readings, chips, shift) for shift in shifts}
    best = min(shifts, key=lambda shift: spread[shift][0])
    print("\n shift   std dev of 'rest of the Mac'")
    for shift in (0.0, 0.5, 1.0, 1.4, 1.5, 1.6, 2.0, 3.0):
        print(f"  {shift:4.2f} s   {spread[shift][0]:5.2f} W")
    print(f"\nBest shift: {best:.2f} s (std dev {spread[best][0]:.2f} W). Without any shift: {spread[0.0][0]:.2f} W.")
    print("Set TickAligner.latency to about this value. In the first measurement (MacBook Pro M4 Pro) it was 1.45 to 1.6 s.")


main()
