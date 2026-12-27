#!/usr/bin/env python3
import argparse
import hashlib
import locale
import os
import sys


def get_system_language() -> str:
    """Rileva se la lingua del sistema operativo è italiano ('it'), altrimenti restituisce 'en'."""
    try:
        locale.setlocale(locale.LC_CTYPE, "")
        loc, _ = locale.getlocale()
        if loc and loc.lower().startswith(("it_", "italian")):
            return "it"
    except Exception:
        pass

    for env_var in ("LC_ALL", "LC_MESSAGES", "LANG", "LANGUAGE"):
        val = os.environ.get(env_var, "")
        if val.lower().startswith("it"):
            return "it"

    return "en"


LANG = get_system_language()

MESSAGES = {
    "it": {
        "banner": "ntCryptoSeed Generator",
        "err_secrets": "Errore critico: il modulo standard 'secrets' non è disponibile (richiede Python 3.6+).",
        "err_mnemonic": "Errore: la libreria 'mnemonic' non è installata.",
        "err_mnemonic_hint": "Installala eseguendo: pip install mnemonic",
        "err_ent_digits": "La stringa di entropia (-e) deve contenere solo caratteri numerici (0-9).",
        "err_ent_len": "La stringa di entropia (-e) deve essere lunga almeno 60 caratteri (inseriti: {count}).",
        "desc": "ntCryptoSeed Generator - Generatore di seed phrase BIP-39 ad alta entropia.",
        "epilog": "Esempio: python ntCryptoSeed.py -len 24 -e 416253116425361245321654231645213645123465123456123456123456",
        "help_len": "Numero di parole della seed phrase: 12 (128 bit) o 24 (256 bit). Default: 12.",
        "help_e": "Stringa facoltativa di entropia fisica (solo cifre, minimo 60 caratteri, es. lanci di dado).",
        "mode_hybrid": "Ibrida (CSPRNG OS + Input fisico SHA-256)",
        "mode_os": "Solo CSPRNG del sistema operativo",
        "lbl_length": "Lunghezza  : {words} parole ({bits} bit)",
        "lbl_mode": "Modalità   : {mode}",
        "lbl_entropy": "Entropia   : {hex}",
        "lbl_seed": "Seed Phrase:",
    },
    "en": {
        "banner": "ntCryptoSeed Generator",
        "err_secrets": "Critical error: standard module 'secrets' is not available (requires Python 3.6+).",
        "err_mnemonic": "Error: 'mnemonic' library is not installed.",
        "err_mnemonic_hint": "Install it by running: pip install mnemonic",
        "err_ent_digits": "The entropy string (-e) must contain only numeric digits (0-9).",
        "err_ent_len": "The entropy string (-e) must be at least 60 characters long (provided: {count}).",
        "desc": "ntCryptoSeed Generator - High-entropy BIP-39 seed phrase generator.",
        "epilog": "Example: python ntCryptoSeed.py -len 24 -e 416253116425361245321654231645213645123465123456123456123456",
        "help_len": "Number of words in the seed phrase: 12 (128-bit) or 24 (256-bit). Default: 12.",
        "help_e": "Optional physical entropy string (digits only, minimum 60 characters, e.g. dice rolls).",
        "mode_hybrid": "Hybrid (OS CSPRNG + Physical input SHA-256)",
        "mode_os": "OS CSPRNG only",
        "lbl_length": "Length     : {words} words ({bits}-bit)",
        "lbl_mode": "Mode       : {mode}",
        "lbl_entropy": "Entropy    : {hex}",
        "lbl_seed": "Seed Phrase:",
    },
}

T = MESSAGES[LANG]

print(T["banner"])
print("-" * len(T["banner"]))

# 1. Verifica delle librerie richieste
try:
    import secrets
except ImportError:
    print(T["err_secrets"], file=sys.stderr)
    sys.exit(1)

try:
    from mnemonic import Mnemonic
except ImportError:
    print(T["err_mnemonic"], file=sys.stderr)
    print(T["err_mnemonic_hint"], file=sys.stderr)
    sys.exit(1)


def valida_entropia(valore: str) -> str:
    """Valida che l'entropia opzionale sia numerica e lunga almeno 60 caratteri."""
    if not valore.isdigit():
        raise argparse.ArgumentTypeError(T["err_ent_digits"])
    if len(valore) < 60:
        raise argparse.ArgumentTypeError(T["err_ent_len"].format(count=len(valore)))
    return valore


def main() -> None:
    parser = argparse.ArgumentParser(
        prog="ntCryptoSeed.py",
        description=T["desc"],
        epilog=T["epilog"],
    )

    parser.add_argument(
        "-len",
        dest="length",
        type=int,
        choices=[12, 24],
        default=12,
        help=T["help_len"],
    )

    parser.add_argument(
        "-e",
        dest="entropy_str",
        type=valida_entropia,
        default=None,
        help=T["help_e"],
    )

    args = parser.parse_args()

    # 16 byte (128 bit) per 12 parole, 32 byte (256 bit) per 24 parole
    num_bytes = 16 if args.length == 12 else 32

    # Genera entropia crittografica dal sistema operativo
    entropia_os = secrets.token_bytes(num_bytes)

    if args.entropy_str:
        entropia_finale = hashlib.sha256(entropia_os + args.entropy_str.encode("utf-8")).digest()[:num_bytes]
        modalita = T["mode_hybrid"]
    else:
        entropia_finale = entropia_os
        modalita = T["mode_os"]

    # Genera la seed phrase BIP-39 (wordlist standard inglese)
    mnemo = Mnemonic("english")
    seed_phrase = mnemo.to_mnemonic(entropia_finale)

    print(T["lbl_length"].format(words=args.length, bits=num_bytes * 8))
    print(T["lbl_mode"].format(mode=modalita))
    print(T["lbl_entropy"].format(hex=entropia_finale.hex()))
    print(f"\n{T['lbl_seed']}\n{seed_phrase}\n")


if __name__ == "__main__":
    main()