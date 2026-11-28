#!/bin/sh
# f9dasm regression tests
#
#   sh test/run.sh            run all tests, compare with test/expected/
#   sh test/run.sh --update   regenerate test/expected/ from the current build
#
# Each test captures stdout, stderr and the exit code of one f9dasm run and
# compares them with test/expected/<name>.txt. The program is built here in
# its standard (non-RB) variant, independent of the Makefile's CCFLAGS, so
# the expected output doesn't depend on local build settings.
# All test input files are generated below, so no binaries are checked in.
# The version number in the banner is replaced by <version>, so a version
# bump doesn't change the expected results; the version checks at the end
# verify that every program reports a valid semantic version instead.

cd "$(dirname "$0")/.." || exit 2
TOP=$(pwd)
OUT=$TOP/test/out
EXP=$TOP/test/expected
UPDATE=0
[ "$1" = "--update" ] && UPDATE=1

rm -rf "$OUT"
mkdir -p "$OUT/in" "$EXP" || exit 2

for p in f9dasm hex2bin mot2bin cmd2mot; do
    ${CC:-cc} -O2 -Wall -Wextra -o "$OUT/$p" $p.c || { echo "build of $p failed"; exit 2; }
done
${CC:-cc} -O2 -Wall -Wextra -D RB_VARIANT=1 -o "$OUT/f9dasm-rb" f9dasm.c ||
    { echo "build of f9dasm (RB variant) failed"; exit 2; }
F9="$OUT/f9dasm"

# bin FILE HEXBYTES... : write the given hex bytes to FILE
bin() {
    f=$1; shift
    : > "$f"
    for b in "$@"; do
        printf "$(printf '\\%03o' "0x$b")" >> "$f"
    done
}

# fill FILE COUNT HEXBYTE : append COUNT copies of HEXBYTE to FILE
fill() {
    i=0
    while [ $i -lt "$2" ]; do
        printf "$(printf '\\%03o' "0x$3")" >> "$1"
        i=$((i + 1))
    done
}

# ---- generate inputs --------------------------------------------------------
cd "$OUT/in" || exit 2

if command -v unzip > /dev/null 2>&1; then
    unzip -q -o "$TOP/sample.zip" || exit 2
else
    echo "NOTE: unzip not found, sample.zip tests are skipped"
fi

# 6809 "skip byte" trick: BEQ jumps into the middle of CMPX #
bin skip.bin 86 01 8C 86 02 27 FC 39
# FLEX record at $FFF0 with 255 bytes (crosses $FFFF) + transfer address
bin flexcross.bin 02 FF F0 FF; fill flexcross.bin 255 00; bin flextail.bin 16 FF F0
cat flextail.bin >> flexcross.bin
# Intel HEX / S19 records crossing $FFFF, and ones ending exactly at $FFFF
printf ':10FFF800121212121212121212121212121212120\n:00000001FF\n' > ihexcross.hex
printf ':10FFF000121212121212121212121212121212120\n:00000001FF\n' > ihexend.hex
printf 'S113FFF012121212121212121212121212121212D0\nS9030000FC\n' > s19end.s19
printf ':0410000086013920A0\nhello\n:0410040086013920A0\n:00000001FF\n' > ihextrunc.hex
# raw binary at the top of memory
: > top.bin; fill top.bin 100 55
# 6301: vectors, SETDP, convenience ops, AIM/OIM indexed forms
# (16 bytes of vectors at $FFF0, all pointing to $F000 outside the image)
: > vec.bin; i=0
while [ $i -lt 8 ]; do bin v.bin F0 00; cat v.bin >> vec.bin; i=$((i + 1)); done
printf 'setdp 10\n' > dp.nfo
bin dp.bin 96 20 39
bin conv.bin 44 56 39
bin aim.bin 61 FF 89 62 0F 00 39
# 6809 encodings without an exact source form, and size-marker cases
bin enc.bin 69 DA  E0 FD 77 B0  3E  1F 0A  34 00  6A 40  E0 E8 05  A6 98 00  A6 99 00 05  39
# long labels
L100=$(printf '%0100d' 0 | tr 0 A)
L101=$(printf '%0101d' 0 | tr 0 B)
B100=$(printf '%0100d' 0 | tr 0 C)
bin rel.bin 8E 10 00 A6 89 10 00 39
printf 'code 0-7\nlabel 3000 %s\nlabel 2000 %s\nrel 0-7 2000\n' "$L100" "$B100" > rel.nfo
printf 'code 0-7\nlabel 3000 %s\n' "$L101" > long.nfo
# info file with mistakes, and a CRLF info file with an INCLUDE
cat > bad.nfo <<'EOF'
* info file with mistakes
code 0-7
cdoe 0
data 2000-1000
label 1003
label zz12 foo
word 10000
rel 1000 xyz
patch 1000 86 1FF
include nosuch.nfo
EOF
printf 'label 0003 Inner\r\n' > crlfinc.nfo
printf '* CRLF info file\r\ninclude crlfinc.nfo\r\n\r\ncomment 0000 start\r\n' > crlf.nfo

# ---- run tests ----------------------------------------------------------------
pass=0; fail=0; failed=""

# t NAME ARGS... : run f9dasm with ARGS and compare with expected/NAME.txt
t() {
    name=$1; shift
    "$F9" "$@" > "$OUT/stdout" 2> "$OUT/stderr"
    rc=$?
    {
        sed -E 's/(f9dasm: .* Disassembler V)[^ ]+$/\1<version>/' "$OUT/stdout"
        echo "--- stderr"
        cat "$OUT/stderr"
        echo "--- exit $rc"
    } > "$OUT/$name.txt"
    if [ $UPDATE = 1 ]; then
        cp "$OUT/$name.txt" "$EXP/$name.txt"
        pass=$((pass + 1))
    elif cmp -s "$OUT/$name.txt" "$EXP/$name.txt"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1)); failed="$failed $name"
        echo "FAIL: $name"
        diff "$EXP/$name.txt" "$OUT/$name.txt" | head -20
    fi
}

if [ -f w23_6c.bin ]; then
    t sample_full   -info w23_6cbin.nfo -offset c000 w23_6c.bin
fi
t skip_byte_label   -6809 -offset 1000 skip.bin
t flex_cross_ffff   flexcross.bin
t ihex_cross_ffff   ihexcross.hex
t ihex_end_ffff     ihexend.hex
t s19_end_ffff      s19end.s19
t ihex_truncated    ihextrunc.hex
t bin_top_of_memory -offset FFF0 top.bin
t m6301_vectors     -6301 -offset fff0 vec.bin
t m6809_vectors     -6809 -offset fff0 vec.bin
t m6301_setdp       -6301 -info dp.nfo dp.bin
t m6301_conv        -6301 -conv conv.bin
t m6301_aim         -6301 aim.bin
t m6809_encodings   -6809 -offset 1000 enc.bin
t m6809_enc_noforced -6809 -noforced -offset 1000 enc.bin
t label_rel_100     -6809 -info rel.nfo rel.bin
t label_too_long    -6809 -info long.nfo rel.bin
t info_errors       -info bad.nfo -offset 1000 skip.bin
t info_crlf         -6809 -info crlf.nfo skip.bin
t err_no_input
t err_unknown_opt   -bogus skip.bin
t err_bad_hex       -begin xyz skip.bin
t err_missing_file  nosuch.bin

# "option out" in an info file must write the same file as -out
printf 'option out %s\n' "$OUT/out_info.asm" > outopt.nfo
rm -f "$OUT/out_cl.asm" "$OUT/out_info.asm"
"$F9" -out "$OUT/out_cl.asm" skip.bin > /dev/null 2>&1
"$F9" -info outopt.nfo skip.bin > /dev/null 2>&1
if [ -s "$OUT/out_info.asm" ] && cmp -s "$OUT/out_cl.asm" "$OUT/out_info.asm"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed="$failed out_info_option"
    echo "FAIL: out_info_option: info file 'option out' not honoured"
fi

# several options on one "option" line (with a trailing comment) must act
# like the same options given one per line
printf 'option 6800\noption asc\noption noaddr\noption cchar #\noption out %s\n' \
    "$OUT/opt_single.asm" > optsingle.nfo
printf 'option 6800 asc noaddr cchar # out %s * trailing comment\n' \
    "$OUT/opt_multi.asm" > optmulti.nfo
rm -f "$OUT/opt_single.asm" "$OUT/opt_multi.asm"
"$F9" -info optsingle.nfo skip.bin > /dev/null 2>&1
"$F9" -info optmulti.nfo skip.bin > /dev/null 2>&1
if [ -s "$OUT/opt_multi.asm" ] && grep -q '^#' "$OUT/opt_multi.asm" &&
   cmp -s "$OUT/opt_single.asm" "$OUT/opt_multi.asm"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed="$failed info_multi_option"
    echo "FAIL: info_multi_option: several options on one OPTION line not honoured"
fi

# v NAME EXPECTED-PATTERN PROGRAM : check that "PROGRAM -version" prints a
# semantic version (MAJOR.MINOR.PATCH with optional +build metadata)
SEMVER='(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)'
v() {
    got=$("$3" -version 2>&1); rc=$?
    if [ $rc = 0 ] && echo "$got" | grep -Eqx "$2"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1)); failed="$failed $1"
        echo "FAIL: $1: got '$got' (exit $rc)"
    fi
}
for p in f9dasm hex2bin mot2bin cmd2mot; do
    v version_$p "$p $SEMVER" "$OUT/$p"
done
v version_f9dasm_rb "f9dasm $SEMVER\+RB" "$OUT/f9dasm-rb"
# the banner must show the same version as -version
want=$("$F9" -version | cut -d' ' -f2)
if "$F9" nosuch.bin 2> /dev/null | grep -q "Disassembler V$want\$"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1)); failed="$failed version_banner"
    echo "FAIL: version_banner: banner doesn't show V$want"
fi

echo
if [ $UPDATE = 1 ]; then
    echo "updated $(ls "$EXP" | wc -l | tr -d ' ') expected results in test/expected/"
    [ $fail = 0 ]; exit
fi
echo "$pass passed, $fail failed${failed:+:$failed}"
[ $fail = 0 ]
