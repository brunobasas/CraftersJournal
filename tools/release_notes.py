"""Deja en CHANGELOG.md solo las notas de la versión que se publica.

    python tools/release_notes.py 0.77.0            reescribe CHANGELOG.md
    python tools/release_notes.py 0.77.0 --print    solo lo escribe en la salida

Lo usa la publicación (.github/workflows/release.yml) antes del empaquetador
(BigWigsMods/packager), que sube CHANGELOG.md como notas a CurseForge y a la versión de
GitHub. Con el historial entero, GitHub la rechazaba: el cuerpo de una versión admite
como mucho 125000 caracteres y CHANGELOG.md pasó de eso en la 0.76.0 (subió a CurseForge
pero no se creó la versión de GitHub). Además, las notas de cada archivo pasan a ser las
suyas, no todo el historial.

Sale con error (y no se publica) si CHANGELOG.md no tiene la sección «## <versión>» o si
aun así pasa del límite.
"""
import re
import sys
from pathlib import Path

GITHUB_MAX = 125000  # caracteres del cuerpo de una versión de GitHub


def notes(text, version):
    """El título del archivo y la sección «## <versión>» (hasta la siguiente «## »), o None.
    El título puede llevar algo entre paréntesis detrás: «## 0.34.3 (beta)»"""
    lines = text.splitlines()
    title = next((l for l in lines if l.startswith("# ")), None)
    start = next((i for i, l in enumerate(lines) if re.fullmatch(r"##\s+v?" + re.escape(version) + r"(\s+\(.*\))?\s*", l)), None)
    if start is None:
        return None
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("## ")), len(lines))
    body = "\n".join(lines[start:end]).rstrip()
    return (title + "\n\n" if title else "") + body + "\n"


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    if not args:
        print(__doc__)
        return 2
    version = args[0].lstrip("v")
    path = Path(args[1]) if len(args) > 1 else Path(__file__).resolve().parent.parent / "CHANGELOG.md"
    out = notes(path.read_text(encoding="utf-8"), version)
    if out is None:
        print(f"{path.name} no tiene la sección «## {version}»: añádela antes de poner la etiqueta.")
        return 1
    if len(out) > GITHUB_MAX:
        print(f"Las notas de la {version} tienen {len(out)} caracteres: GitHub admite {GITHUB_MAX}.")
        return 1
    if "--print" in argv:
        sys.stdout.reconfigure(encoding="utf-8")
        print(out, end="")
    else:
        path.write_text(out, encoding="utf-8", newline="\n")
        print(f"{path.name}: solo la {version} ({len(out)} caracteres)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
