"""Coleta reproduzivel da etapa CUDA no Windows. Execute no terminal x64 do MSVC."""
import csv
from datetime import datetime
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

src = Path(__file__).resolve().parent
stamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")
out = src / ("coleta_" + stamp)
out.mkdir()


def run(args, cwd, log=None):
    print("Executando", subprocess.list2cmdline(list(map(str, args))), flush=True)
    if log is None:
        subprocess.run(args, cwd=cwd, check=True)
    else:
        with (out / log).open("wb") as stream:
            subprocess.run(args, cwd=cwd, stdout=stream, stderr=subprocess.STDOUT, check=True)


with TemporaryDirectory(dir=out) as temp:
    work = Path(temp)
    gpu = work / "mandelbrot_cuda.exe"
    cpu = work / "medir_sequencial.exe"
    run(["nvcc", "-O3", "--fmad=false", "-Xcompiler=/fp:strict", src / "mandelbrot_cuda.cu", "-o", gpu], work, "build_cuda.log")
    run(["gcc", "-O3", "-std=c11", "-ffp-contract=off", "-msse2", "-mfpmath=sse", src / "medir_sequencial.c", "-o", cpu, "-lm"], work, "build_cpu.log")
    run([gpu, "65", "67", "32", "8", "1", "--verificar", "--sem-saida", "--csv", out / "teste_pequeno.csv"], work, "teste_pequeno.log")
    run([cpu, "4096", "4096", "5"], work, "baseline_local.csv")
    for cena, nome in [("vista", "vista_completa"), ("vale", "vale_cavalos_marinhos")]:
        run([gpu, "4096", "4096", "32", "8", "1", "--cena", cena, "--verificar", "--csv", out / (cena + "_validacao.csv")], work, cena + "_validacao.log")
        run([sys.executable, src / "comparar_bin.py", f"referencia_{nome}_4096x4096.bin", f"saida_cuda/{nome}_4096x4096_b32x8.bin", "4096", "4096"], work, cena + "_comparacao.log")
    run([sys.executable, src / "executar_experimentos.py", gpu, "--reps", "5"], out)
    run([sys.executable, src / "analisar_resultados.py", "experimentos_cuda", "--baseline", "baseline_local.csv"], out)
    escala = out / "escala"
    escala.mkdir()
    for w, blocos in [(2048, 34), (4096, 34), (4096, 68), (4096, 136)]:
        nome = f"escala_{w}_b{blocos}"
        run([gpu, str(w), str(w), "8", "8", "5", "--cena", "vista", "--blocos", str(blocos), "--verificar", "--sem-saida", "--csv", escala / (nome + ".csv")], work, escala / (nome + ".log"))
    shutil.copy2(src / "coletar_pendencias.cmd", work)
    run(["cmd", "/d", "/c", "coletar_pendencias.cmd"], work)
    extra = next(work.glob("coleta_final_*"))
    for f in extra.iterdir():
        shutil.copy2(f, out if f.name == "ambiente.txt" else escala)

files = list((out / "experimentos_cuda").glob("*_b*.csv")) + list(escala.glob("*.csv"))
if len(files) != 16:
    raise ValueError("Quantidade inesperada de configuracoes.")
for f in files:
    with f.open(encoding="utf-8-sig") as stream:
        rows = list(csv.DictReader(stream))
    if [r["rep"] for r in rows] != list("12345") or any(r["validacao_exata"] != "1" for r in rows):
        raise ValueError(f"Coleta incompleta em {f}")
archive = out.with_suffix(".zip")
with ZipFile(archive, "w", ZIP_DEFLATED) as z:
    for f in sorted(out.rglob("*")):
        if f.is_file():
            z.write(f, f.relative_to(out))
print("Concluido:", archive)
