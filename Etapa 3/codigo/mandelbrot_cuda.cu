/*
 * DEC107 - Etapa 3: Mandelbrot em CUDA (double).
 * Linux: nvcc -O3 --fmad=false -Xcompiler=-ffp-contract=off mandelbrot_cuda.cu -o mandelbrot_cuda
 * Windows (terminal de desenvolvimento do Visual Studio):
 * nvcc -O3 --fmad=false -Xcompiler=/fp:strict mandelbrot_cuda.cu -o mandelbrot_cuda.exe
 * Uso: mandelbrot_cuda [W H BX BY REP] [--cena vista|vale|custo|espiral|todas]
 *                      [--verificar] [--sem-saida] [--csv arquivo.csv] [--blocos N]
 * O valor de escape e o indice i (base zero), como nos codigos anteriores.
 */
#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>
#include <limits.h>
#include <math.h>
#include <chrono>
#ifdef _WIN32
#include <direct.h>
#else
#include <sys/stat.h>
#endif

#define CUDA(call)                                                                      \
  do                                                                                    \
  {                                                                                     \
    cudaError_t e = (call);                                                             \
    if (e != cudaSuccess)                                                               \
    {                                                                                   \
      fprintf(stderr, "CUDA: %s (%s:%d)\n", cudaGetErrorString(e), __FILE__, __LINE__); \
      exit(EXIT_FAILURE);                                                               \
    }                                                                                   \
  } while (0)

typedef struct {
  double rmin, rmax, imin, imax;
  int limite;
  const char *nome;
} Cena;

static double agora(void) {
  return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

static void falha(const char *msg) {
  fprintf(stderr, "%s\n", msg);
  exit(EXIT_FAILURE);
}

/* A mesma ordem das operacoes da referencia; compilacao sem contracao FMA. */
__host__ __device__ static int32_t escape(double cr, double ci, int limite) {
  double zr = 0.0, zi = 0.0;
  for (int i = 0; i < limite; ++i) {
    double novo_zr = zr * zr - zi * zi + cr;
    double novo_zi = 2.0 * zr * zi + ci;
    zr = novo_zr;
    zi = novo_zi;
    if (zr * zr + zi * zi > 4.0)
      return i;
  }
  return limite;
}

__global__ void mandelbrot_kernel(int32_t *imagem, int w, int h, int limite, double rmin, double rmax, double imin, double imax) {
  unsigned int px = blockIdx.x * blockDim.x + threadIdx.x;
  unsigned int py = blockIdx.y * blockDim.y + threadIdx.y;
  if (px >= (unsigned int)w || py >= (unsigned int)h)
    return;
  double cr = rmin + ((double)px / (double)(w - 1)) * (rmax - rmin);
  double ci = imin + ((double)py / (double)(h - 1)) * (imax - imin);
  imagem[(size_t)py * w + px] = escape(cr, ci, limite);
}

/* Cada bloco lancado percorre os tiles com passo igual ao numero de blocos. */
__global__ void mandelbrot_blocos_fixos(int32_t *imagem, int w, int h, Cena c, unsigned int tiles_x, size_t total_tiles) {
  for (size_t tile = blockIdx.x; tile < total_tiles; tile += gridDim.x) {

    size_t x = (tile % tiles_x) * blockDim.x + threadIdx.x;
    size_t y = (tile / tiles_x) * blockDim.y + threadIdx.y;

    if (x < (size_t)w && y < (size_t)h) {
      double cr = c.rmin + ((double)x / (w - 1)) * (c.rmax - c.rmin);
      double ci = c.imin + ((double)y / (h - 1)) * (c.imax - c.imin);
      imagem[y * w + x] = escape(cr, ci, c.limite);
    }
  }
}

static void lancar(int32_t *imagem, int w, int h, Cena c, dim3 bloco, dim3 tiles, int blocos_fixos) {
  if (blocos_fixos) {
    mandelbrot_blocos_fixos<<<blocos_fixos, bloco>>>(imagem, w, h, c, tiles.x, (size_t)tiles.x * tiles.y);
  }
  else {
    mandelbrot_kernel<<<tiles, bloco>>>(imagem, w, h, c.limite, c.rmin, c.rmax, c.imin, c.imax);
  }
}

/* CPU usada apenas para validacao; este tempo NAO e o baseline oficial anterior. */
static void validar(const int32_t *imagem, int w, int h, Cena c) {
  size_t diferentes = 0;
  long long erro_max = 0;
  for (int y = 0; y < h; ++y) {
    double ci = c.imin + ((double)y / (h - 1)) * (c.imax - c.imin);
    for (int x = 0; x < w; ++x) {
      double cr = c.rmin + ((double)x / (w - 1)) * (c.rmax - c.rmin);
      long long delta = (long long)imagem[(size_t)y * w + x] - escape(cr, ci, c.limite);
      if (delta < 0)
        delta = -delta;
      if (delta)
        ++diferentes;
      if (delta > erro_max)
        erro_max = delta;
    }
  }
  printf("Validacao: %zu diferentes de %zu; erro maximo=%lld\n", diferentes, (size_t)w * h, erro_max);
  /* Exige igualdade exata; a tolerancia do enunciado requer justificativa externa. */
  if (diferentes)
    falha("Validacao exata falhou. Nao use estes tempos no ranking sem investigar.");
}

/* Proxies de trabalho, calculados no host FORA das medicoes CUDA.
 * C_bloco = soma de iteracoes realmente executadas; F = max(C)/media(C).
 * U = soma(iteracoes)/(32*soma(maximo de cada warp)); nao e ocupacao medida.
 */
static void carga(const int32_t *a, int w, int h, int limite, dim3 b, dim3 g, int blocos_fixos, double *fator, double *utilizacao) {
  double soma = 0, maior = 0, capacidade = 0;
  double *por_bloco = blocos_fixos ? (double *)calloc(blocos_fixos, sizeof(double)) : NULL;
  if (blocos_fixos && !por_bloco)
    falha("Falha ao alocar diagnostico de carga.");
  unsigned int nt = b.x * b.y;
  for (unsigned int gy = 0; gy < g.y; ++gy) {
    for (unsigned int gx = 0; gx < g.x; ++gx) {
      double trabalho = 0;
      for (unsigned int base = 0; base < nt; base += 32) {
        int maximo = 0;
        for (unsigned int t = base; t < base + 32 && t < nt; ++t) {
          unsigned int x = gx * b.x + t % b.x, y = gy * b.y + t / b.x;
          if (x >= (unsigned int)w || y >= (unsigned int)h)
            continue;
          int v = a[(size_t)y * w + x];
          int n = v < limite ? v + 1 : limite;
          trabalho += n;
          if (n > maximo)
            maximo = n;
        }
        capacidade += 32.0 * maximo;
      }
      soma += trabalho;
      if (por_bloco)
        por_bloco[((size_t)gy * g.x + gx) % blocos_fixos] += trabalho;
      else if (trabalho > maior)
        maior = trabalho;
    }
  }
  for (int i = 0; i < blocos_fixos; ++i)
    if (por_bloco[i] > maior)
      maior = por_bloco[i];
  free(por_bloco);
  double blocos = blocos_fixos ? blocos_fixos : (double)g.x * g.y;
  *fator = maior / (soma / blocos);
  *utilizacao = capacidade > 0 ? soma / capacidade : 0;
}

static void salvar(const int32_t *a, int w, int h, Cena c, int mapa, dim3 b) {
  char nome[256];
  snprintf(nome, sizeof nome, "saida_cuda/%s_%dx%d_b%ux%u.bin", c.nome, w, h, b.x, b.y);
  FILE *f = fopen(nome, "wb");
  if (!f)
    falha("Nao foi possivel criar BIN.");
  size_t n = (size_t)w * h, gravados = fwrite(a, sizeof(int32_t), n, f);
  int erro = fclose(f);
  if (gravados != n || erro)
    falha("Erro ao gravar BIN.");
  snprintf(nome, sizeof nome, "saida_cuda/%s_%dx%d_b%ux%u.ppm", c.nome, w, h, b.x, b.y);
  f = fopen(nome, "wb");
  if (!f)
    falha("Nao foi possivel criar PPM.");
  fprintf(f, "P6\n%d %d\n255\n", w, h);
  const unsigned char paleta[][3] = {{11, 29, 58}, {18, 56, 110}, {31, 111, 180}, {34, 182, 200}, {240, 180, 41}, {255, 243, 209}};
  const unsigned char inferno[][3] = {{0, 0, 4}, {40, 11, 84}, {101, 21, 110}, {159, 42, 99}, {212, 72, 66}, {245, 125, 21}, {250, 193, 39}, {252, 255, 164}};
  for (int y = h - 1; y >= 0; --y)
    for (int x = 0; x < w; ++x) {
      int v = a[(size_t)y * w + x];
      unsigned char rgb[3];
      if (!mapa && v >= c.limite) {
        rgb[0] = 10;
        rgb[1] = 29;
        rgb[2] = 57;
      }
      else {
        double t = mapa ? (double)v / c.limite : log1p((double)v) / log1p((double)c.limite);
        const unsigned char (*p)[3] = mapa ? inferno : paleta;
        int ultima = mapa ? 7 : 5;
        double pos = t * ultima;
        int i = (int)pos;
        if (i >= ultima)
          i = ultima - 1;
        for (int k = 0; k < 3; ++k)
          rgb[k] = (unsigned char)(p[i][k] + (p[i + 1][k] - p[i][k]) * (pos - i));
      }
      if (fwrite(rgb, 1, 3, f) != 3)
        falha("Erro ao gravar PPM.");
    }
  erro = ferror(f);
  if (fclose(f) || erro)
    falha("Erro ao fechar PPM.");
}

static int inteiro(const char *s) {
  errno = 0;
  char *fim;
  long n = strtol(s, &fim, 10);
  if (errno || !*s || *fim || n < 1 || n > INT_MAX)
    falha("Argumento inteiro invalido.");
  return (int)n;
}

int main(int argc, char **argv) {
  int w = 4096, h = 4096, bx = 32, by = 8, reps = 5, verificar = 0, sem_saida = 0, selecionada = -1;
  const char *csv_nome = "resultados_cuda.csv";
  int pos = 1, blocos_fixos = 0;
  if (argc > 1 && strncmp(argv[1], "--", 2)) {
    if (argc < 6)
      falha("Informe os cinco valores: W H BX BY REP.");
    w = inteiro(argv[1]);
    h = inteiro(argv[2]);
    bx = inteiro(argv[3]);
    by = inteiro(argv[4]);
    reps = inteiro(argv[5]);
    pos = 6;
  }
  for (; pos < argc; ++pos) {
    if (!strcmp(argv[pos], "--verificar"))
      verificar = 1;
    else if (!strcmp(argv[pos], "--sem-saida"))
      sem_saida = 1;
    else if (!strcmp(argv[pos], "--blocos") && pos + 1 < argc)
      blocos_fixos = inteiro(argv[++pos]);
    else if (!strcmp(argv[pos], "--csv") && pos + 1 < argc)
      csv_nome = argv[++pos];
    else if (!strcmp(argv[pos], "--cena") && pos + 1 < argc) {
      const char *s = argv[++pos];
      if (!strcmp(s, "todas"))
        selecionada = -1;
      else if (!strcmp(s, "vista"))
        selecionada = 0;
      else if (!strcmp(s, "vale"))
        selecionada = 1;
      else if (!strcmp(s, "custo"))
        selecionada = 2;
      else if (!strcmp(s, "espiral"))
        selecionada = 3;
      else
        falha("Cena invalida: vista, vale, custo, espiral ou todas.");
    }
    else
      falha("Opcao invalida. Consulte o uso no inicio do arquivo.");
  }
  if (w < 2 || h < 2)
    falha("W e H devem ser maiores que 1.");
  if ((size_t)w > SIZE_MAX / (size_t)h / sizeof(int32_t))
    falha("Resolucao excede size_t.");
  size_t bytes = (size_t)w * h * sizeof(int32_t);
  double t = agora();
  CUDA(cudaSetDevice(0));
  CUDA(cudaFree(0));
  double inicializacao = agora() - t;
  cudaDeviceProp prop;
  CUDA(cudaGetDeviceProperties(&prop, 0));
  if (bx > prop.maxThreadsDim[0] || by > prop.maxThreadsDim[1] ||
      (long long)bx * by > prop.maxThreadsPerBlock)
    falha("Bloco excede os limites da GPU.");
  dim3 bloco(bx, by), grade((unsigned int)(((size_t)w + bx - 1) / bx), (unsigned int)(((size_t)h + by - 1) / by));
  dim3 lancamento = blocos_fixos ? dim3(blocos_fixos, 1) : grade;
  if (lancamento.x > (unsigned int)prop.maxGridSize[0] || lancamento.y > (unsigned int)prop.maxGridSize[1])
    falha("Grade excede os limites da GPU.");
  if (blocos_fixos && (size_t)blocos_fixos > (size_t)grade.x * grade.y)
    falha("Numero de blocos excede o numero de tiles.");
  int driver, runtime;
  CUDA(cudaDriverGetVersion(&driver));
  CUDA(cudaRuntimeGetVersion(&runtime));
  cudaFuncAttributes attr;
  int ativos;
  if (blocos_fixos) {
    CUDA(cudaFuncGetAttributes(&attr, mandelbrot_blocos_fixos));
    CUDA(cudaOccupancyMaxActiveBlocksPerMultiprocessor(&ativos, mandelbrot_blocos_fixos, bx * by, 0));
  }
  else {
    CUDA(cudaFuncGetAttributes(&attr, mandelbrot_kernel));
    CUDA(cudaOccupancyMaxActiveBlocksPerMultiprocessor(&ativos, mandelbrot_kernel, bx * by, 0));
  }
  double ocupacao = (double)(ativos * ((bx * by + 31) / 32)) / (prop.maxThreadsPerMultiProcessor / 32);
  printf("GPU: %s | CC %d.%d | SMs %d | VRAM %zu MiB\n", prop.name, prop.major, prop.minor, prop.multiProcessorCount, prop.totalGlobalMem / (1024 * 1024));
  printf("Driver API: %d | Runtime: %d | Bloco: %dx%d | Grade: %ux%u\n", driver, runtime, bx, by, lancamento.x, lancamento.y);
  printf("Registradores/thread: %d | Ocupacao teorica: %.2f%% | Inicializacao: %.6f s\n", attr.numRegs, 100 * ocupacao, inicializacao);
  int32_t *host = NULL, *device = NULL;
  t = agora();
  CUDA(cudaMallocHost((void **)&host, bytes));
  CUDA(cudaMalloc((void **)&device, bytes));
  double alocacao = agora() - t;
  printf("Alocacao host pinned + device: %.6f s | D2H por imagem: %zu bytes\n", alocacao, bytes);
  cudaEvent_t ini, meio, fim;
  CUDA(cudaEventCreate(&ini));
  CUDA(cudaEventCreate(&meio));
  CUDA(cudaEventCreate(&fim));
  FILE *csv = fopen(csv_nome, "w");
  if (!csv)
    falha("Nao foi possivel criar CSV.");
  fprintf(csv, "cena,w,h,max_iter,bx,by,gx,gy,rep,kernel_s,d2h_s,total_s,h2d_matriz_s,escrita_s,flb_blocos,u_warp_proxy,ocupacao_teorica,sms,validacao_exata,init_s,aloc_s\n");
  if (!sem_saida) {
#ifdef _WIN32
    int r = _mkdir("saida_cuda");
#else
    int r = mkdir("saida_cuda", 0755);
#endif
    if (r && errno != EEXIST)
      falha("Nao foi possivel criar saida_cuda.");
  }
  double meia_altura = 0.0015 * (double)h / w;
  Cena cenas[] = {
      {-2, 1, -1.5, 1.5, 1000, "vista_completa"},
      {-0.743643887 - 0.0015, -0.743643887 + 0.0015, 0.131825904 - meia_altura, 0.131825904 + meia_altura, 5000, "vale_cavalos_marinhos"},
      {-2, 1, -1.5, 1.5, 1000, "mapa_de_custo"},
      {-0.16070135 - 0.004, -0.16070135 + 0.004, 1.0375665 - 0.004, 1.0375665 + 0.004, 3000, "zoom_espiral"}};
  for (int s = 0; s < 4; ++s) {
    if (selecionada >= 0 && selecionada != s)
      continue;
    Cena c = cenas[s];
    printf("\nCena: %s\n", c.nome);
    fflush(stdout);
    /* Aquecimento, copia, validacao e diagnostico excluidos das repeticoes. */
    lancar(device, w, h, c, bloco, grade, blocos_fixos);
    CUDA(cudaGetLastError());
    CUDA(cudaDeviceSynchronize());
    CUDA(cudaMemcpy(host, device, bytes, cudaMemcpyDeviceToHost));
    if (verificar)
      validar(host, w, h, c);
    double flb, u;
    carga(host, w, h, c.limite, bloco, grade, blocos_fixos, &flb, &u);
    printf("FLB por trabalho/bloco: %.6f | U_warp proxy: %.6f\n", flb, u);
    /* Reaquece depois da validacao CPU, que pode demorar varios segundos. */
    lancar(device, w, h, c, bloco, grade, blocos_fixos);
    CUDA(cudaGetLastError());
    CUDA(cudaDeviceSynchronize());
    for (int r = 0; r < reps; ++r) {
      t = agora();
      CUDA(cudaEventRecord(ini));
      lancar(device, w, h, c, bloco, grade, blocos_fixos);
      CUDA(cudaGetLastError());
      CUDA(cudaEventRecord(meio));
      CUDA(cudaMemcpyAsync(host, device, bytes, cudaMemcpyDeviceToHost));
      CUDA(cudaEventRecord(fim));
      CUDA(cudaEventSynchronize(fim));
      double total = agora() - t;
      float k_ms, c_ms;
      CUDA(cudaEventElapsedTime(&k_ms, ini, meio));
      CUDA(cudaEventElapsedTime(&c_ms, meio, fim));
      double escrita = 0;
      if (r == reps - 1 && !sem_saida) {
        t = agora();
        salvar(host, w, h, c, s == 2, bloco);
        escrita = agora() - t;
      }
      printf("Rep %d: kernel=%.6f s | D2H=%.6f s | total=%.6f s | escrita=%.6f s\n", r + 1, k_ms / 1000.0, c_ms / 1000.0, total, escrita);
      fprintf(csv, "%s,%d,%d,%d,%d,%d,%u,%u,%d,%.9f,%.9f,%.9f,0,%.9f,%.9f,%.9f,%.9f,%d,%d,%.9f,%.9f\n", c.nome, w, h, c.limite, bx, by, lancamento.x, lancamento.y, r + 1, k_ms / 1000.0, c_ms / 1000.0, total, escrita, flb, u, ocupacao, prop.multiProcessorCount, verificar, inicializacao, alocacao);
      fflush(stdout);
    }
  }
  int erro = ferror(csv);
  if (fclose(csv) || erro)
    falha("Erro ao gravar CSV.");
  CUDA(cudaEventDestroy(ini));
  CUDA(cudaEventDestroy(meio));
  CUDA(cudaEventDestroy(fim));
  CUDA(cudaFree(device));
  CUDA(cudaFreeHost(host));
  return EXIT_SUCCESS;
}
