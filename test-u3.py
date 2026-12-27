import re, sys, subprocess, itertools
from pathlib import Path
from clock_plan import wave
report = Path(sys.argv[1]).read_text().split('; Clock to Output Times')[1].split('\n\n')[0]
pins = 'M68K_VMA_n M68K_E LTCH_D_RD_L LTCH_D_RD_U LTCH_D_WR_OE_n LTCH_A_OE_n M68K_RW M68K_LDS_n M68K_UDS_n M68K_AS_n PI_TXN_IN_PROGRESS'.split()
options = []
for i,name in enumerate(pins):
    row, = [s.split(';') for s in report.splitlines() if s.startswith('; '+name+' ')]
    delay=max(float(row[3]),float(row[4]))
    if not 0<delay<=13: raise ValueError((name,delay))
    options.append(f'.D{i}({delay})')
d=Path('build/u3')
d.mkdir(exist_ok=True)
s=Path('u3_tb.v').read_text()
old='.D2(8.545),.D3(8.545),.D9(11.906)'
assert old in s
(d/'probe.v').write_text(s.replace(old, ','.join(options)))
n=0
for duty,p,lag in itertools.product((40,50,60),range(8),(10,30)):
    period,high=wave('129.6',duty)
    out=d/f'{duty}-{p}-{lag}'
    subprocess.run(['iverilog','-g2012','-s','u3_tb',f'-Pu3_tb.HIGH_NS={high}',f'-Pu3_tb.LOW_NS={round(period-high,3)}',f'-Pu3_tb.PHASE={p}',f'-Pu3_tb.LAG={lag}','-o',out,'model/BBU.v','rtl/pistorm.v','bbu_tb.v',d/'probe.v'],check=True)
    sim=subprocess.run(['vvp','-n',out],capture_output=True,text=True)
    log=sim.stdout+sim.stderr
    out.with_suffix('.log').write_text(log)
    if sim.returncode or 'PASS U3 witness' not in log or 'PASS BBU lag=' not in log or 'FATAL' in log: raise RuntimeError(log)
    n+=1
print('PASS U3 fitted',n)
