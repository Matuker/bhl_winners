//! `sz-sim check-state`: zapis i porównanie stanu serwera przed i po restarcie (spec 05 §6, spec 10 §2 R6/R7).
//!
//! Spec każe porównywać stan „bez `rev` i `now_ms`”. Podpowiedź planu nie jest zapisywana i liczy się
//! na nowo, a `forecasts[].series` jest liczone „od teraz” — oba pola z natury różnią się po restarcie,
//! więc domyślnie są dodatkowo pomijane (jawnie wypisane). `--strict` przywraca dosłowną regułę ze spec.

use std::path::Path;

use anyhow::{Context, Result};
use serde_json::Value;

use crate::panel::PanelClient;

/// Pola pomijane zawsze (spec).
pub const SPEC_IGNORED: &[&str] = &["rev", "now_ms"];
/// Pola pomijane domyślnie, z uzasadnieniem w nagłówku modułu.
pub const EXTRA_IGNORED: &[&str] = &["plan", "forecasts[].series"];

fn remove_path(v: &mut Value, segs: &[&str]) {
    let Some((first, rest)) = segs.split_first() else { return };
    let (key, each) = match first.strip_suffix("[]") {
        Some(k) => (k, true),
        None => (*first, false),
    };
    let Some(obj) = v.as_object_mut() else { return };
    if rest.is_empty() && !each {
        obj.remove(key);
        return;
    }
    if let Some(child) = obj.get_mut(key) {
        if each {
            if let Some(arr) = child.as_array_mut() {
                for e in arr {
                    if rest.is_empty() {
                        continue;
                    }
                    remove_path(e, rest);
                }
            }
        } else {
            remove_path(child, rest);
        }
    }
}

/// Usuwa ze stanu pola z listy (ścieżki z kropkami; `x[]` = każdy element tablicy `x`).
pub fn normalize(state: &Value, ignore: &[String]) -> Value {
    let mut v = state.clone();
    for p in ignore {
        let segs: Vec<&str> = p.split('.').collect();
        remove_path(&mut v, &segs);
    }
    v
}

fn short(v: &Value) -> String {
    let s = v.to_string();
    if s.chars().count() > 80 {
        format!("{}…", s.chars().take(80).collect::<String>())
    } else {
        s
    }
}

/// Różnice między dwoma dokumentami JSON jako lista „ścieżka: oczekiwano … jest …”.
pub fn diff(expected: &Value, actual: &Value) -> Vec<String> {
    let mut out = Vec::new();
    diff_into("", expected, actual, &mut out);
    out
}

fn diff_into(path: &str, a: &Value, b: &Value, out: &mut Vec<String>) {
    if out.len() >= 40 {
        return;
    }
    match (a, b) {
        (Value::Object(x), Value::Object(y)) => {
            for (k, xv) in x {
                let p = if path.is_empty() { k.clone() } else { format!("{path}.{k}") };
                match y.get(k) {
                    Some(yv) => diff_into(&p, xv, yv, out),
                    None => out.push(format!("{p}: oczekiwano {}, pole zniknęło", short(xv))),
                }
            }
            for (k, yv) in y {
                if !x.contains_key(k) {
                    let p = if path.is_empty() { k.clone() } else { format!("{path}.{k}") };
                    out.push(format!("{p}: nowe pole {}", short(yv)));
                }
            }
        }
        (Value::Array(x), Value::Array(y)) => {
            if x.len() != y.len() {
                out.push(format!("{path}: oczekiwano {} elementów, jest {}", x.len(), y.len()));
            }
            for (i, (xv, yv)) in x.iter().zip(y).enumerate() {
                diff_into(&format!("{path}[{i}]"), xv, yv, out);
            }
        }
        _ => {
            if a != b {
                out.push(format!("{path}: oczekiwano {}, jest {}", short(a), short(b)));
            }
        }
    }
}

/// Lista pól do pominięcia dla trybu porównania.
pub fn ignore_list(strict: bool, extra: &[String]) -> Vec<String> {
    let mut v: Vec<String> = SPEC_IGNORED.iter().map(|s| s.to_string()).collect();
    if !strict {
        v.extend(EXTRA_IGNORED.iter().map(|s| s.to_string()));
    }
    v.extend(extra.iter().cloned());
    v
}

/// Zapisuje pełny stan serwera do pliku (surowy JSON; normalizacja dopiero przy porównaniu).
pub fn save(panel: &PanelClient, path: &Path) -> Result<usize> {
    let st = panel.state_json()?;
    let text = serde_json::to_string_pretty(&st)?;
    std::fs::write(path, &text).with_context(|| format!("zapis stanu do {}", path.display()))?;
    Ok(text.len())
}

/// Porównuje bieżący stan z zapisanym; zwraca listę różnic (pusta = stan identyczny).
pub fn compare(panel: &PanelClient, path: &Path, strict: bool, extra: &[String]) -> Result<Vec<String>> {
    let saved: Value = serde_json::from_str(
        &std::fs::read_to_string(path).with_context(|| format!("odczyt zapisanego stanu z {}", path.display()))?,
    )?;
    let now = panel.state_json()?;
    let ign = ignore_list(strict, extra);
    Ok(diff(&normalize(&saved, &ign), &normalize(&now, &ign)))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn normalizacja_usuwa_rev_now_i_serie() {
        let s = json!({"rev": 3, "now_ms": 9, "plan": {"id": 1}, "stock": [{"qty": 2}],
                       "forecasts": [{"site_id": 1, "series": [[1, 2]]}]});
        let n = normalize(&s, &ignore_list(false, &[]));
        assert_eq!(n, json!({"stock": [{"qty": 2}], "forecasts": [{"site_id": 1}]}));
        let strict = normalize(&s, &ignore_list(true, &[]));
        assert!(strict.get("plan").is_some() && strict.get("rev").is_none());
    }

    #[test]
    fn roznice_sa_wskazane_sciezka() {
        let a = json!({"orders": [{"id": 1, "state": "closed"}], "x": 1});
        let b = json!({"orders": [{"id": 1, "state": "offered"}], "x": 1});
        let d = diff(&a, &b);
        assert_eq!(d.len(), 1);
        assert!(d[0].starts_with("orders[0].state"), "{d:?}");
        assert!(diff(&a, &a).is_empty());
    }
}
