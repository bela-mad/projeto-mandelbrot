"""Resume repeticoes; speedup somente com baseline medido na maquina da GPU.
Uso: python analisar_resultados.py experimentos_cuda --baseline baseline_local.csv
Opcional: --graficos (requer matplotlib).
"""
import argparse
import csv
from collections import defaultdict
from pathlib import Path
from statistics import median

def resumir(pasta, baseline=None):
    base=defaultdict(list)
    if baseline:
        with baseline.open(encoding='utf-8-sig') as f:
            for r in csv.DictReader(f):
                base[(r['cena'],r['w'],r['h'],r['max_iter'])].append(float(r['total_s']))
    grupos=defaultdict(list)
    for arq in sorted(pasta.glob('*.csv')):
        if arq.name=='resumo_cuda.csv': continue
        with arq.open(encoding='utf-8-sig') as f:
            for r in csv.DictReader(f):
                if 'kernel_s' not in r: continue
                if r.get('validacao_exata')!='1':
                    raise ValueError(f'{arq.name}: resultados sem validacao exata; execute --verificar.')
                grupos[tuple(r[k] for k in ['cena','w','h','max_iter','bx','by'])].append(r)
    if not grupos: raise ValueError('Nenhum resultado CUDA validado encontrado.')
    saida=[]
    for chave,linhas in sorted(grupos.items()):
        r=dict(zip(['cena','w','h','max_iter','bx','by'],chave))
        r['repeticoes']=len(linhas)
        for metrica in ['kernel_s','d2h_s','total_s']:
            valores=[float(x[metrica]) for x in linhas]
            r[metrica+'_mediana']=median(valores)
            r[metrica+'_min']=min(valores); r[metrica+'_max']=max(valores)
        for k in ['flb_blocos','u_warp_proxy','ocupacao_teorica','sms']:
            r[k]=median(float(x[k]) for x in linhas)
        for k in ['speedup_total','speedup_kernel','eficiencia_por_sm_pct']:
            r[k]=''
        tempos=base.get(chave[:4])
        if tempos:
            ts=median(tempos)
            r['speedup_total']=ts/r['total_s_mediana']
            r['speedup_kernel']=ts/r['kernel_s_mediana']
            r['eficiencia_por_sm_pct']=100*r['speedup_total']/r['sms']
        saida.append(r)
    return saida

def graficos(rows,pasta):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    cenas=sorted(set((r['cena'],r['w'],r['h']) for r in rows))
    for cena,w,h in cenas:
        r=[x for x in rows if (x['cena'],x['w'],x['h'])==(cena,w,h)]
        x=list(range(len(r))); labels=[f"{a['bx']}x{a['by']}" for a in r]
        fig,ax=plt.subplots(figsize=(8,4.8))
        y=[a['total_s_mediana'] for a in r]
        ax.bar(x,y,color='#665399',label='Total host (kernel + retorno + controle)')
        ax.errorbar(x,y,yerr=[[v-a['total_s_min'] for a,v in zip(r,y)],
                            [a['total_s_max']-v for a,v in zip(r,y)]],fmt='none',color='black',capsize=4)
        ax.plot(x,[a['kernel_s_mediana'] for a in r],'o--',color='#21867a',label='Kernel')
        ax.set_xticks(x,labels); ax.set(xlabel='Bloco de threads',ylabel='Tempo (s)',title=f'{cena} - {w} x {h}')
        ax.legend(fontsize=8); fig.tight_layout(); fig.savefig(pasta/f'{cena}_{w}x{h}_tempos.png',dpi=180); plt.close(fig)

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('pasta',type=Path); p.add_argument('--baseline',type=Path)
    p.add_argument('--graficos',action='store_true'); a=p.parse_args()
    try: rows=resumir(a.pasta,a.baseline)
    except (OSError,ValueError,KeyError,ZeroDivisionError) as e: p.exit(1,str(e)+'\n')
    with (a.pasta/'resumo_cuda.csv').open('w',newline='',encoding='utf-8') as f:
        writer=csv.DictWriter(f,fieldnames=list(rows[0]));writer.writeheader();writer.writerows(rows)
    if a.graficos: graficos(rows,a.pasta)
    print('Resumo salvo. Campos vazios de speedup indicam falta de baseline local.')
