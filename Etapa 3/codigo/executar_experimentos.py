"""Executa as duas cenas obrigatorias e cinco formatos de bloco.
Uso: python executar_experimentos.py ./mandelbrot_cuda [--w 4096 --h 4096 --reps 5]
Cada execucao valida a matriz contra a CPU; nao continua apos erro.
"""
import argparse
from pathlib import Path
import subprocess

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('executavel',type=Path)
p.add_argument('--w',type=int,default=4096); p.add_argument('--h',type=int,default=4096)
p.add_argument('--reps',type=int,default=5)
a=p.parse_args()
if a.w<2 or a.h<2 or a.reps<1: p.error('Dimensoes >=2 e repeticoes >=1.')
exe=str(a.executavel.resolve(strict=True))
out=Path('experimentos_cuda'); out.mkdir(exist_ok=True)
for cena in ['vista','vale']:
    for bx,by in [(8,8),(16,16),(32,4),(32,8),(32,16)]:
        nome=f'{cena}_{a.w}x{a.h}_b{bx}x{by}'
        cmd=[exe,str(a.w),str(a.h),str(bx),str(by),str(a.reps),'--cena',cena,
             '--sem-saida','--verificar','--csv',str(out/(nome+'.csv'))]
        print('Executando',nome,flush=True)
        with (out/(nome+'.log')).open('w',encoding='utf-8') as log:
            subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,check=True)
print('Concluido. CSVs e logs em experimentos_cuda.')
