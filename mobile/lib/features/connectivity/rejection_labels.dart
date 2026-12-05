// Etykiety przyczyn odrzucenia komunikatu (docs/spec/03-model-danych-i-protokol.md, kolejność weryfikacji).

/// Kody przyczyn z rdzenia (np. `BadSignature`) na polskie etykiety.
/// Przyczyna, której nie znamy (np. już polska etykieta z danych wzorcowych), zostaje bez zmian.
String rejectionLabel(String reason) {
  final key = reason.replaceAll(RegExp(r'[\s_-]'), '').toLowerCase();
  return switch (key) {
    'malformed' => 'uszkodzony komunikat',
    'unknownauthor' => 'nieznany autor',
    'badsignature' => 'nieważny podpis',
    'revoked' => 'autor unieważniony',
    'unauthorized' => 'brak uprawnień',
    'wrongscope' => 'zły zakres',
    'expired' => 'komunikat wygasł',
    'equivocation' => 'sprzeczne duplikaty',
    _ => reason,
  };
}

/// Łączna liczba odrzuconych komunikatów.
int rejectedTotal(Map<String, int> rejected) => rejected.values.fold(0, (a, b) => a + b);
