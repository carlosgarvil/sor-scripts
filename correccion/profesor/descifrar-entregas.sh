#!/usr/bin/env bash
# ============================================================
#  descifrar-entregas.sh
#  LO EJECUTA EL PROFESOR en Ubuntu. Descifra con openssl todas las
#  entregas .cms de una carpeta (por ejemplo, la descarga de Classroom)
#  y saca un resumen con alumno, cliente, resultado y SID del dominio.
#
#  Uso:
#    ./descifrar-entregas.sh CARPETA
#
#  Por defecto busca la clave en ~/certificado-sor. Se puede cambiar:
#    CLAVE=/ruta/profesor_privada.key CERT=/ruta/profesor_publico.pem ./descifrar-entregas.sh CARPETA
# ============================================================
set -u

CARPETA="${1:-}"
CLAVE="${CLAVE:-$HOME/certificado-sor/profesor_privada.key}"
CERT="${CERT:-$HOME/certificado-sor/profesor_publico.pem}"

if [[ -z "$CARPETA" || ! -d "$CARPETA" ]]; then
    echo "Uso: $0 CARPETA_CON_LAS_ENTREGAS" >&2
    exit 1
fi
for f in "$CLAVE" "$CERT"; do
    [[ -r "$f" ]] || { echo "No encuentro $f" >&2; exit 1; }
done

read -rsp "Frase de paso de la clave privada: " FRASE; echo
export FRASE

RESUMEN="$CARPETA/resumen_entregas_$(date +%Y-%m-%d_%H-%M).csv"
echo "Archivo;Alumno;Cliente;Resultado;SID del dominio;Aviso" > "$RESUMEN"

# Saca el valor de una línea "Etiqueta : valor" del informe descifrado
campo() { grep -m1 -E "^$1[[:space:]]*:" "$2" | sed -E "s|^$1[[:space:]]*:[[:space:]]*||" | tr -d '\r'; }

total=0; ok=0
while IFS= read -r -d '' cms; do
    total=$((total + 1))
    txt="${cms%.cms}.txt"
    if openssl cms -decrypt -inform PEM -in "$cms" -inkey "$CLAVE" -recip "$CERT" \
            -passin env:FRASE -out "$txt.tmp" 2>/dev/null; then
        # Windows puede cifrar el texto en UTF-16: si es así, se pasa a UTF-8
        if [[ $(tr -d '\000' < "$txt.tmp" | wc -c) -ne $(wc -c < "$txt.tmp") ]]; then
            iconv -f UTF-16LE -t UTF-8 "$txt.tmp" | sed '1s/^\xEF\xBB\xBF//' > "$txt"
        else
            sed '1s/^\xEF\xBB\xBF//' "$txt.tmp" > "$txt"
        fi
        rm -f "$txt.tmp"
        ok=$((ok + 1))
        alumno=$(campo "Alumno/a" "$txt")
        cliente=$(campo "Cliente" "$txt")
        resultado=$(grep -m1 "Comprobaciones correctas:" "$txt" | sed -E 's/.*correctas:[[:space:]]*//' | tr -d '\r')
        sid=$(campo "Dominio: SID" "$txt")
        echo "$(basename "$cms");$alumno;$cliente;$resultado;$sid;" >> "$RESUMEN"
        echo "OK     $(basename "$cms")  ->  $alumno  ($resultado)"
    else
        rm -f "$txt.tmp"
        echo "ERROR  $(basename "$cms")  (no se pudo descifrar: ¿clave o frase de paso incorrecta, o archivo dañado?)"
        echo "$(basename "$cms");;;;;NO SE PUDO DESCIFRAR" >> "$RESUMEN"
    fi
done < <(find "$CARPETA" -type f -name '*.cms' -print0 | sort -z)

unset FRASE

# Dos entregas con el mismo SID de dominio salen del mismo laboratorio
awk -F';' 'NR>1 && $5!="" {n[$5]++} END {for (s in n) if (n[s]>1) print s}' "$RESUMEN" > "$RESUMEN.rep"
if [[ -s "$RESUMEN.rep" ]]; then
    while IFS= read -r sid; do
        sed -i "/;$sid;/ s/;\$/;MISMO DOMINIO QUE OTRA ENTREGA/" "$RESUMEN"
    done < "$RESUMEN.rep"
    echo
    echo "ATENCIÓN: hay entregas que vienen del mismo dominio (mismo SID). Revísalas en el resumen."
fi
rm -f "$RESUMEN.rep"

echo
echo "Descifradas $ok de $total. Resumen: $RESUMEN"
if command -v column >/dev/null; then column -s';' -t < "$RESUMEN"; else cat "$RESUMEN"; fi
