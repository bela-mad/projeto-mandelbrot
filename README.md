# Benchmark de Geração do Conjunto de Mandelbrot

Projeto desenvolvido para a disciplina **DEC107 – Processamento Paralelo**, do curso de Ciência da Computação da Universidade Estadual de Santa Cruz (UESC).

O projeto compara implementações sequencial e paralelas do conjunto de Mandelbrot em CPU e GPU, analisando tempo de execução, speedup, eficiência e balanceamento de carga.

- **Etapa 1 — OpenMP:** paralelismo em memória compartilhada.
- **Etapa 2 — MPI:** paralelismo em memória distribuída, com distribuição por blocos e cíclica de linhas.
- **Etapa 3 — CUDA:** paralelismo em GPU, com análise da configuração dos blocos e da divergência entre threads de um warp.

**Autoras:** Alícia Oliveira Araújo e Isabela Madureira Argolo

## Implementações

O projeto possui quatro versões principais:

- [`Etapa 1/mandelbrot_sequencial.c`](Etapa%201/mandelbrot_sequencial.c): implementação sequencial em C;
- [`Etapa 1/mandelbrot_openmp.c`](Etapa%201/mandelbrot_openmp.c): implementação paralela utilizando OpenMP;
- [`Etapa 2/mandelbrot_mpi.c`](Etapa%202/mandelbrot_mpi.c): implementação paralela utilizando MPI;
- [`Etapa 3/codigo/mandelbrot_cuda.cu`](Etapa%203/codigo/mandelbrot_cuda.cu): implementação paralela utilizando CUDA.

Os programas geram quatro representações do conjunto:

1. Vista completa;
2. Vale dos Cavalos-Marinhos;
3. Mapa de custo computacional;
4. Zoom em uma região com formação em espiral.

Os arquivos gerados ficam em `saida/` nas versões da etapa 1, em `saida_mpi/` na versão MPI e em `saida_cuda/` na versão CUDA, dentro da pasta de execução. A implementação MPI mantém o cálculo por pixel, sem otimização por simetria.

## Requisitos

Os comandos das etapas 1 e 2 são para o terminal PowerShell, que pode ser utilizado dentro do VS Code.

- GCC de 64 bits, com suporte a OpenMP para a etapa 1 e para os testes comparativos;
- Microsoft MPI Runtime e Microsoft MPI SDK para a etapa 2;
- comandos `gcc` e `mpiexec` disponíveis no terminal;
- GPU NVIDIA compatível, driver, CUDA Toolkit e compilador C++ do Visual Studio (MSVC) para a etapa 3;
- Python 3 para executar os scripts de coleta e comparação da etapa 3.

## Etapa 1 — Sequencial e OpenMP

Os comandos desta seção devem ser executados na pasta `Etapa 1`. A partir da raiz do projeto:

```powershell
cd ".\Etapa 1"
```

### Versão sequencial

No Windows com GCC:

```bash
gcc mandelbrot_sequencial.c -o mandelbrot_sequencial.exe -O3 -std=c11 -msse2 -mfpmath=sse -lm
```

Execução:

```powershell
.\mandelbrot_sequencial.exe
```

### Versão OpenMP

```bash
gcc mandelbrot_openmp.c -o mandelbrot_openmp.exe -O3 -std=c11 -msse2 -mfpmath=sse -fopenmp -lm
```

Exemplo de execução no PowerShell:

```powershell
$env:OMP_NUM_THREADS = "4"
$env:OMP_DYNAMIC = "FALSE"
$env:OMP_SCHEDULE = "dynamic,1"

.\mandelbrot_openmp.exe
```

O número de threads pode ser alterado por `OMP_NUM_THREADS` e a política de escalonamento por `OMP_SCHEDULE`.

Exemplos:

```powershell
$env:OMP_SCHEDULE = "static,1"
$env:OMP_SCHEDULE = "dynamic,8"
$env:OMP_SCHEDULE = "guided,32"
```

### Resolução

A versão OpenMP utiliza `4096 × 4096` por padrão, mas também permite informar a resolução pela linha de comando:

```powershell
.\mandelbrot_openmp.exe 2048 2048
```

Esse recurso foi utilizado principalmente nos testes de escalabilidade fraca.

### Balanceamento de carga

Para compilar a versão utilizada na medição do balanceamento entre as threads:

```bash
gcc mandelbrot_openmp.c -o mandelbrot_openmp_carga.exe -O3 -msse2 -mfpmath=sse -fopenmp -DMEDIR_CARGA -lm
```

A execução informa:

- menor tempo entre as threads (`Tmin`);
- maior tempo (`Tmax`);
- tempo médio (`Tmedio`);
- fator de balanceamento de carga (`FLB`).

### Testes da etapa 1

Os experimentos incluíram:

- execução sequencial;
- escalabilidade forte;
- escalabilidade fraca;
- comparação entre as políticas `static`, `dynamic` e `guided`;
- diferentes tamanhos de `chunk`;
- análise de balanceamento de carga.

Cada configuração foi executada três vezes, utilizando a mediana dos tempos para a análise.

### Saídas

A versão OpenMP gera:

- imagens no formato `.ppm`;
- matrizes de contagem no formato `.bin`.

A escrita dos arquivos é medida separadamente do tempo utilizado para o cálculo do Mandelbrot.

## Etapa 2 — MPI

Nesta etapa, as linhas da imagem são divididas entre processos. Foram implementadas duas estratégias:

- **Blocos:** cada processo calcula uma faixa de linhas contíguas.
- **Cíclica:** as linhas são distribuídas alternadamente entre os processos.

Cada processo calcula seus pixels, e o processo 0 reúne os resultados com `MPI_Gatherv`. Na distribuição cíclica, ele também reorganiza as linhas na ordem da imagem.

### Compilação

A partir da **raiz do repositório**, entre na pasta da etapa 2:

```powershell
cd ".\Etapa 2"
```

Compile com os caminhos padrão do Microsoft MPI SDK:

```powershell
gcc mandelbrot_mpi.c -O3 -std=c11 -msse2 -mfpmath=sse -I"C:/Program Files (x86)/Microsoft SDKs/MPI/Include" -L"C:/Program Files (x86)/Microsoft SDKs/MPI/Lib/x64" -lmsmpi -lm -o mandelbrot_mpi.exe
```

### Execução

Execute as estratégias com quatro processos:

```powershell
mpiexec -n 4 .\mandelbrot_mpi.exe blocos
mpiexec -n 4 .\mandelbrot_mpi.exe ciclica
```

O número após `-n` define a quantidade de processos.

### Resolução

A versão MPI utiliza `4096 × 4096` por padrão. Para informar outra resolução:

```powershell
mpiexec -n 4 .\mandelbrot_mpi.exe ciclica 2048 2048
```

### Balanceamento de carga e comunicação

A execução informa:

- tempo de cálculo com espera, coleta e reordenação;
- menor tempo entre os processos (`Tmin`), maior tempo (`Tmax`) e tempo médio (`Tmedio`);
- fator de balanceamento de carga, identificado como `FLB` no programa;
- tempos de espera, `Gatherv` e reordenação;
- tempo de escrita dos arquivos, quando habilitada.

A espera na barreira também reflete o desbalanceamento entre processos.

### Testes da etapa 2

Os experimentos incluíram:

- comparação entre as distribuições por blocos e cíclica;
- comparação com as versões sequencial e OpenMP;
- escalabilidade forte e fraca;
- análise de balanceamento de carga e custo de coleta;
- verificação de corretude das matrizes de contagem.

Os testes utilizaram a vista completa e o Vale dos Cavalos-Marinhos, com 1, 2, 4 e 8 processos ou threads. Cada configuração de desempenho foi executada três vezes após aquecimento, utilizando a mediana dos tempos para a análise.

### Saídas

A versão MPI gera:

- imagens no formato `.ppm`;
- matrizes de contagem no formato `.bin`.

Os arquivos ficam em `saida_mpi/`. A escrita é medida separadamente do tempo de cálculo com coleta.

## Etapa 3 — CUDA

Nesta etapa, cada thread calcula a contagem de iterações de um pixel. As threads são organizadas em blocos bidimensionais, e a matriz de contagens é copiada da GPU para a CPU ao final do cálculo. Como os pixels podem exigir números diferentes de iterações, o formato do bloco influencia a distribuição do trabalho entre as threads de um mesmo warp.

### Compilação

No Windows, abra o **x64 Native Tools Command Prompt for VS**. A partir da raiz do repositório, entre na pasta do código e compile a versão CUDA:

```bat
cd "Etapa 3\codigo"
nvcc -O3 --fmad=false -Xcompiler=/fp:strict mandelbrot_cuda.cu -o mandelbrot_cuda.exe
```

### Execução e resolução

Para executar a vista completa em `4096 × 4096`, com blocos de `32 × 8` threads e cinco repetições:

```bat
mandelbrot_cuda.exe 4096 4096 32 8 5 --cena vista --verificar --csv vista.csv
```

Os cinco argumentos indicam, nessa ordem, a largura e a altura da imagem, a largura e a altura do bloco e o número de repetições. Para executar o Vale dos Cavalos-Marinhos, use `--cena vale`. A opção `--verificar` compara a matriz obtida no aquecimento com o cálculo na CPU.

### Balanceamento de carga e transferência

O programa registra o tempo do kernel, o tempo de cópia da matriz para a CPU e o tempo total até o retorno dos dados. A distribuição de carga é analisada pelo número de iterações por bloco e por uma estimativa da fração de trabalho útil das threads de cada warp. A escrita em disco é medida separadamente.

### Testes da etapa 3

Os experimentos incluíram:

- verificação das matrizes da vista completa e do vale por comparação com os arquivos binários da versão sequencial;
- comparação dos blocos `8 × 8`, `16 × 16`, `32 × 4`, `32 × 8` e `32 × 16`;
- cálculo do speedup em relação ao sequencial da mesma máquina e da eficiência por multiprocessador da GPU;
- testes de escalabilidade em uma única GPU, variando o número de blocos lançados com `--blocos`. Na análise forte, a resolução permaneceu em `4096 × 4096`. Na análise fraca, a resolução e a quantidade de blocos aumentaram mantendo constante a média de pixels por bloco.

Cada configuração de desempenho foi executada cinco vezes após aquecimento, utilizando a mediana dos tempos para a análise. Para repetir a coleta completa, execute na pasta `Etapa 3/codigo`:

```bat
python coletar_etapa3.py
```

### Saídas

Na execução direta, as imagens `.ppm` e as matrizes `.bin` ficam em `saida_cuda/`. O arquivo indicado por `--csv` contém as medições de cada repetição. A coleta completa gera uma pasta e um ZIP com os resultados e o registro do ambiente.

Os comandos de cada teste estão no [README da etapa 3](Etapa%203/codigo/README.md). Os resultados são discutidos no [relatório CUDA](Etapa%203/relatorio_etapa3_cuda.pdf).

## Nota de Transparência sobre o Uso de IA

Este projeto contou com o auxílio do **ChatGPT** como ferramenta de apoio na revisão do código, na adaptação do kernel CUDA para os testes de escalabilidade, na preparação e correção dos scripts de testes, na geração de gráficos e na revisão da escrita dos relatórios.

Todo o conteúdo produzido ou modificado com auxílio da ferramenta foi revisado, testado e validado pelas autoras. As autoras assumem total responsabilidade pela correção lógica do código, precisão dos resultados apresentados e integridade acadêmica do material entregue.

Alícia Oliveira Araújo e Isabela Madureira Argolo - 01 de dezembro de 2026
