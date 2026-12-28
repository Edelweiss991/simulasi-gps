#!/usr/bin/env python3
"""Keygen kode aktivasi Simulasi GPS.

Kode = 4 char masa aktif (hari sejak epoch, base32; ZZZZ = seumur hidup)
+ 16 char HMAC-SHA256, total 20 char, grup 4 (XXXX-XXXX-XXXX-XXXX-XXXX).

Pemakaian:
  python3 tools/keygen.py SGPS-ABCD-EFGH-JKLM           # 30 hari (default)
  python3 tools/keygen.py SGPS-ABCD-EFGH-JKLM --days 90
  python3 tools/keygen.py SGPS-ABCD-EFGH-JKLM --lifetime
  python3 tools/keygen.py --from-android-id 6a2b...      # turunkan Device ID dulu
  python3 tools/keygen.py --verify SGPS-ABCD-EFGH-JKLM KODE
"""
import argparse
import datetime
import hashlib
import hmac

ALPHA = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
# Sama dengan _secretObf di lib/main.dart (XOR 0x5A).
SECRET_OBF = [
    198, 100, 115, 198, 123, 168, 185, 114, 122, 236, 151, 232, 189, 25,
    113, 107, 204, 201, 34, 166, 185, 104, 119, 21, 140, 159, 39, 133, 218,
    18, 10, 32,
]
LIFETIME_DAY = 32**4 - 1  # 1048575, sama dengan lifetimeDay di main.dart
EPOCH = datetime.date(1970, 1, 1)


def secret() -> bytes:
    return bytes(b ^ 0x5A for b in SECRET_OBF)


def b32_bytes(data: bytes, n: int) -> str:
    value = bits = 0
    out = ""
    for b in data:
        value = (value << 8) | b
        bits += 8
        while bits >= 5 and len(out) < n:
            bits -= 5
            out += ALPHA[(value >> bits) & 31]
        if len(out) >= n:
            break
    return out


def b32_num(v: int, n: int = 4) -> str:
    out = ""
    for _ in range(n):
        out = ALPHA[v % 32] + out
        v //= 32
    return out


def expected_code(device_id: str, expiry_day: int) -> str:
    mac = hmac.new(
        secret(), f"{device_id}|{expiry_day}".encode(), hashlib.sha256
    ).digest()
    return b32_num(expiry_day) + b32_bytes(mac, 16)


def fmt(code: str) -> str:
    return "-".join(code[i : i + 4] for i in range(0, len(code), 4))


def device_id_from_android_id(android_id: str) -> str:
    digest = hashlib.sha256(
        f"sgps-device|{android_id}".encode()
    ).digest()
    raw = b32_bytes(digest, 12)
    return f"SGPS-{raw[0:4]}-{raw[4:8]}-{raw[8:12]}"


def today_day() -> int:
    return (datetime.date.today() - EPOCH).days


def main() -> int:
    p = argparse.ArgumentParser(
        description="Keygen kode aktivasi Simulasi GPS"
    )
    p.add_argument(
        "device_id",
        nargs="?",
        help="Device ID aplikasi (format SGPS-xxxx-xxxx-xxxx)",
    )
    p.add_argument(
        "--days", type=int, default=30, help="Masa aktif dalam hari (default 30)"
    )
    p.add_argument("--lifetime", action="store_true", help="Kode seumur hidup")
    p.add_argument(
        "--from-android-id",
        metavar="ANDROID_ID",
        help="Hitung Device ID dari ANDROID_ID HP lalu buat kode 30 hari",
    )
    p.add_argument(
        "--verify",
        nargs=2,
        metavar=("DEVICE_ID", "KODE"),
        help="Verifikasi kode untuk device id",
    )
    args = p.parse_args()

    if args.verify:
        dev, code = args.verify
        clean = "".join(c for c in code.upper() if c.isalnum())
        if len(clean) != 20:
            print("TIDAK VALID: panjang harus 20 karakter")
            return 1
        try:
            exp = 0
            for ch in clean[:4]:
                exp = exp * 32 + ALPHA.index(ch)
        except ValueError:
            print("TIDAK VALID: karakter bukan base32")
            return 1
        ok = fmt(expected_code(dev.upper(), exp)).replace("-", "") == clean
        if ok:
            expiry = EPOCH + datetime.timedelta(days=exp)
            kind = "seumur hidup" if exp >= LIFETIME_DAY else f"kedaluwarsa {expiry}"
            print(f"VALID — masa aktif {kind}")
        else:
            print("TIDAK VALID: HMAC tidak cocok dengan device id ini")
        return 0 if ok else 1

    device = args.device_id
    if args.from_android_id:
        device = device_id_from_android_id(args.from_android_id.strip())
        print(f"Device ID: {device}")
    if not device:
        p.error("device_id diperlukan (atau pakai --from-android-id / --verify)")

    day = LIFETIME_DAY if args.lifetime else today_day() + args.days
    code = fmt(expected_code(device.upper().strip(), day))
    expiry = EPOCH + datetime.timedelta(days=day)
    print(f"Kode: {code}")
    print(f"Masa aktif: {day} hari sejak epoch (sampai {expiry})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())