#!/usr/bin/env python3
"""Merges Docs/en_part*.json (Indonesian key -> English) into App/Resources/Localizable.xcstrings."""
import json, glob
en = {}
for f in sorted(glob.glob('Docs/en_part*.json')):
    en.update(json.load(open(f)))
strings = {k: {"localizations": {"en": {"stringUnit": {"state": "translated", "value": v}}}} for k, v in sorted(en.items())}
# Plural forms for keys shown through Text("...\(n)...") or L("...", n) (one / other).
PLURAL = {"%lld hari lagi": ("%lld day left", "%lld days left"),
          "%lld kategori lewat %@": ("%lld category over by %@", "%lld categories over by %@"),
          "masih tertutup sisa dari %lld kategori lain.": ("still covered by %lld other.", "still covered by %lld others."),
          "%lld kategori melebihi batasnya.": ("%lld category is past its limit.", "%lld categories are past their limit."),
          "%lld transaksi": ("%lld transaction", "%lld transactions"),
          "%lld transaksi tersimpan": ("%lld transaction saved", "%lld transactions saved"),
          "Tampilkan %lld transaksi": ("Show %lld transaction", "Show %lld transactions"),
          "%lld kategori": ("%lld category", "%lld categories"),
          "%lld filter": ("%lld filter", "%lld filters"),
          "%lld periode lalu": ("%lld past period", "%lld past periods"),
          "untuk %lld hari": ("for %lld day", "for %lld days"),
          "%lld akun": ("%lld account", "%lld accounts"),
          "%1$@, %2$lld dompet, %3$@": ("%1$@, %2$lld wallet, %3$@", "%1$@, %2$lld wallets, %3$@"),
          "Buka Dompet, %lld dompet": ("Open Wallets, %lld wallet", "Open Wallets, %lld wallets"),
          "Total saldo · %lld akun": ("Total balance · %lld account", "Total balance · %lld accounts")}
for k, (one, other) in PLURAL.items():
    unit = lambda v: {"stringUnit": {"state": "translated", "value": v}}
    strings[k] = {"localizations": {"en": {"variations": {"plural": {"one": unit(one), "other": unit(other)}}}}}
json.dump({"sourceLanguage": "id", "strings": strings, "version": "1.0"},
          open('App/Resources/Localizable.xcstrings', 'w'), ensure_ascii=False, indent=2)
print(len(strings), "keys")
