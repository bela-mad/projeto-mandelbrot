"""Comparacao independente de matrizes int32 little-endian, em blocos de memoria.
Uso: python comparar_bin.py referencia.bin cuda.bin W H
Saida 0: exata; 2: dentro da tolerancia, mas exige justificativa; 1: invalida.
"""
import array
import argparse
from pathlib import Path
import sys

def comparar(ref, gpu, w, h):
    n = w * h
    if w < 2 or h < 2 or ref.stat().st_size != n * 4 or gpu.stat().st_size != n * 4:
        raise ValueError('Tamanho do BIN diferente de W*H*4 bytes.')
    diferentes = maior = 0
    with ref.open('rb') as a, gpu.open('rb') as b:
        while True:
            x = array.array('i'); y = array.array('i')
            bloco = a.read(4 * 65536)
            if not bloco: break
            x.frombytes(bloco); y.frombytes(b.read(len(bloco)))
            if x.itemsize != 4: raise ValueError('Esta plataforma nao usa int32 em array i.')
            if sys.byteorder != 'little': x.byteswap(); y.byteswap()
            for u, v in zip(x, y):
                d = abs(u-v)
                diferentes += d != 0
                maior = max(maior, d)
    status = 0 if not diferentes else (2 if diferentes * 10000 <= n and maior <= 1 else 1)
    return diferentes, maior, status

if __name__ == '__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('referencia',type=Path); p.add_argument('cuda',type=Path)
    p.add_argument('w',type=int); p.add_argument('h',type=int)
    args=p.parse_args()
    try: d,m,s=comparar(args.referencia,args.cuda,args.w,args.h)
    except (OSError,ValueError) as e: p.exit(1,str(e)+'\n')
    print(f'Diferentes: {d}; percentual: {100*d/(args.w*args.h):.8f}%; erro maximo: {m}')
    print({0:'IGUALDADE EXATA',2:'TOLERANCIA NUMERICA: exige justificativa; nao e aprovacao automatica',1:'REPROVADO'}[s])
    sys.exit(s)
