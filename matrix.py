"""Run from se-socket. No programming or comparison against other designs."""
import itertools
import math
import re
import subprocess
import sys
from clock_plan import wave
from pathlib import Path

profile, mode = sys.argv[1:3]
pin_options = []
if mode == 'fitted':
    report = Path(sys.argv[3]).read_text().split('; Clock to Output Times')[1].split('\n\n')[0]
    pins = 'M68K_VMA_n M68K_E LTCH_D_RD_L LTCH_D_RD_U LTCH_D_WR_OE_n LTCH_A_OE_n M68K_RW M68K_LDS_n M68K_UDS_n M68K_AS_n PI_TXN_IN_PROGRESS'.split()
    for index,name in enumerate(pins):
        row, = [line.split(';') for line in report.splitlines() if line.startswith('; '+name+' ')]
        delay = max(float(row[3]),float(row[4]))
        if not 0 < delay <= 13:
            raise ValueError((name,delay))
        pin_options.append(f'-Pbbu_tb.D{index}={delay}')
period,_ = wave(profile,50)
phases = range(math.ceil(period))
edge = {'100':18, '108':25}.get(profile,30)
special = ('burst','random','reset','peripheral')
if mode == 'bbu':
    cases = itertools.product((10, 18), phases, range(4))
elif mode in ('random','reset','peripheral'):
    cases = itertools.product((edge,), (0,), range(4))
elif mode in ('guard','fitted'):
    cases = itertools.product((30,), phases, range(4))
elif mode == 'jitter':
    cases = itertools.product((edge,), phases, (3,))
elif mode == 'burst':
    cases = itertools.product((10,), (0,), range(4))
elif mode == 'stress':
    cases = itertools.product((20, 25, 30), phases, (3,))
elif mode == 'ideal':
    cases = itertools.product((30,), phases, (3,))
else:
    raise ValueError(mode)
root = Path('build') / f'{mode}-{profile}'
root.mkdir(parents=True, exist_ok=True)
failures = 0
results = []
duties = (40,50,60) if profile == '129.6' else (50,)
for (lag,phase,cfg),duty in itertools.product(cases,duties):
    out = root / f'{lag}-{phase}-{cfg}-{duty}'
    _,high = wave(profile,duty)
    options = [f'-Pbbu_tb.{key}={value}' for key, value in [('LAG',lag),('PHASE',phase),('CFG',cfg),('HIGH_NS',high),('LOW_NS',round(period-high,3))]]
    if mode == 'guard':
        options.append('-Pbbu_tb.PAD=13')
    options.extend(pin_options)
    if mode in ('jitter','guard','fitted'):
        options.append('-Pbbu_tb.JITTER_NS=0.05')
    if mode == 'ideal':
        options.extend(f'-Pbbu_tb.{key}=0' for key in ('PAD','INPUT_NS','LATCH'))
    subprocess.run(['iverilog','-g2012','-s','bbu_tb',*options,'-o',out,'model/BBU.v','rtl/pistorm.v','bbu_tb.v'],check=True)
    sim = subprocess.run(['vvp','-n',out,'+'+mode],capture_output=True,text=True,timeout=45)
    log = sim.stdout+sim.stderr
    out.with_suffix('.log').write_text(log)
    marker = f'PASS BBU lag={lag} phase={phase} cfg={cfg} margin='
    match = re.search('^'+marker+r'([0-9.]+)$',log,re.M)
    ok = sim.returncode == 0 and match and (mode not in special or f'PASS {mode} ' in log)
    if not ok:
        failures += 1
        print(out, log.strip())
    else:
        if mode in special:
            print(log.splitlines()[0],f'duty={duty}')
        results.append((lag,float(match[1])))
for lag in sorted({lag for lag,_ in results}):
    values = [value for delay,value in results if delay==lag]
    print(f'{mode} {profile} MHz lag={lag} passed={len(values)} min_AS_margin_ns={min(values):.3f}')
print(f'{mode} {profile} MHz passed={len(results)} failed={failures}')
sys.exit(int(failures != 0))
