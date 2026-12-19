"""Offline Pi clock planning. Never accesses GPIO or modifies host settings."""
import argparse
import re
from fractions import Fraction
from pathlib import Path

PROFILES = {k: Fraction(k) for k in ('100','108','125','129.6','150','200')}
PROFILES['133'] = Fraction(400,3)


def wave(profile, duty):
    if not 40 <= duty <= 60:
        raise ValueError('duty must be 40..60')
    ps = 1_000_000 // PROFILES[profile]
    return ps / 1000, (ps * duty // 100) / 1000


def divider(parent, profile):
    div = parent / PROFILES[profile]
    if div.denominator != 1 or not 2 <= div <= 4095:
        raise ValueError('no exact integer divider for this reported parent')
    return int(div)


def parse(text):
    rows = set(re.findall(r'CPLD clock on GPIO 4: PLLC_PER (\d+) MHz / (\d+) = (\d+) MHz', text))
    if len(rows) != 1:
        raise ValueError('missing or conflicting clock reports')
    parent, div, rate = map(int, rows.pop())
    if not 2 <= div <= 4095 or parent // div != rate or not rate:
        raise ValueError('inconsistent clock report')
    return parent, div


def constraints(profile, source):
    duties = (40,50,60) if profile == '129.6' else (50,)
    for duty in duties:
        period, high = wave(profile,duty)
        line = (f'create_clock -name {{PI_CLK}} -period {period:.3f} '
                f'-waveform {{0.000 {high:.3f}}} [get_ports {{PI_CLK}}]')
        text, count = re.subn(r'^create_clock -name \{PI_CLK\} .*$',line,source,flags=re.M)
        if count != 1:
            raise ValueError('expected exactly one PI_CLK constraint')
        # Cover the 50 ps per half-cycle perturbation used by make jitter.
        text += '\nset_clock_uncertainty -setup 0.100 -from [get_clocks PI_CLK] -to [get_clocks PI_CLK]\n'
        Path(f'duty{duty}.sdc').write_text(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('profile', choices=PROFILES)
    parser.add_argument('--log', type=Path)
    parser.add_argument('--sdc', type=Path)
    parser.add_argument('--duty', type=int, default=50)
    args = parser.parse_args()
    if args.sdc:
        constraints(args.profile,args.sdc.read_text())
        return
    if args.log is None:
        print('%.3f %.3f' % wave(args.profile,args.duty))
        return
    parent, active = parse(args.log.read_text(errors='replace'))
    target = divider(parent,args.profile)
    print(f'Reported parent {parent} MHz / {active} = {parent/active:g} MHz; requested /{target} = {parent/target:g} MHz')
    if active != target:
        parser.exit(2,'MISMATCH: do not deploy with this reported clock.\n')
    print('Nominal divider matches. This log does not verify live frequency, jitter or duty.')


if __name__ == '__main__':
    try:
        main()
    except ValueError as exc:
        raise SystemExit(str(exc))
