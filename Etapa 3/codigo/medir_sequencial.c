/* Usa a funcao ORIGINAL, sem editar o arquivo da etapa anterior.
 * gcc -O3 -std=c11 -ffp-contract=off -msse2 -mfpmath=sse medir_sequencial.c -o medir_sequencial -lm
 * Uso: medir_sequencial [W H REP] > baseline_local.csv
 * Calcula as duas cenas obrigatorias; tempos incluem malloc e excluem I/O.
 */
#define main main_da_etapa_1
#include "referencias/mandelbrot_sequencial.c"
#undef main
#include <errno.h>
#include <limits.h>

static int numero(const char *s) {
  errno=0; char *fim; long n=strtol(s,&fim,10);
  if(errno || !*s || *fim || n<1 || n>INT_MAX) exit(EXIT_FAILURE);
  return (int)n;
}
int main(int argc,char **argv) {
  int w=4096,h=4096,reps=5;
  if(argc!=1 && argc!=4) { fprintf(stderr,"Uso: medir_sequencial [W H REP]\n"); return 1; }
  if(argc==4) { w=numero(argv[1]); h=numero(argv[2]); reps=numero(argv[3]); }
  if(w<2 || h<2 || (size_t)w>SIZE_MAX/(size_t)h/sizeof(int32_t)) return 1;
  double dy=0.0015*(double)h/w;
  double a[2][4]={{-2,1,-1.5,1.5},{-0.743643887-0.0015,-0.743643887+0.0015,0.131825904-dy,0.131825904+dy}};
  const char *nomes[]={"vista_completa","vale_cavalos_marinhos"};
  int limites[]={1000,5000};
  puts("cena,w,h,max_iter,rep,total_s");
  for(int s=0;s<2;++s) {
    for(int r=-1;r<reps;++r) {
      double inicio=tempo_atual();
      int32_t *p=mandelbrot(a[s][0],a[s][1],a[s][2],a[s][3],w,h,limites[s]);
      double t=tempo_atual()-inicio;
      if(r>=0) printf("%s,%d,%d,%d,%d,%.9f\n",nomes[s],w,h,limites[s],r+1,t);
      if(r==reps-1) {
        char nome[256]; snprintf(nome,sizeof nome,"referencia_%s_%dx%d.bin",nomes[s],w,h);
        FILE *f=fopen(nome,"wb"); if(!f) return 1;
        size_t n=(size_t)w*h, gravados=fwrite(p,sizeof(int32_t),n,f);
        int erro=fclose(f); if(gravados!=n || erro) return 1;
      }
      free(p);
    }
  }
  return 0;
}
