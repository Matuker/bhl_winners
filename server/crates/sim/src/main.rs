//! sz-sim — symulator telefonów SZTAFETA (spec 10 §4, spec 11). Własność paczki R8.

use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use clap::{Parser, Subcommand, ValueEnum};
use sz_domain::Scenario;
use sz_sim::scenario::{self, Options, Pace};
use sz_sim::{checkstate, measure, panel::PanelClient, seed};

#[derive(Debug, Parser)]
#[command(name = "sz-sim", version, about = "Symulator telefonów SZTAFETA: scenariusz E2E, pokaz bez sprzętu, pomiar transferu")]
struct Cli {
    #[command(subcommand)]
    command: Cmd,
}

#[derive(Debug, Clone, Copy, ValueEnum)]
enum PaceArg {
    /// Bez odstępów (test).
    Fast,
    /// Odstępy 2 s między krokami (pokaz).
    Demo,
}

#[derive(Debug, Subcommand)]
enum Cmd {
    /// Odtwarza scenariusz na symulowanych telefonach.
    Scenario {
        #[command(subcommand)]
        which: ScenarioCmd,
    },
    /// Mierzy rozmiary i oszczędność kompresji na trzech paczkach wzorcowych.
    Measure {
        /// Adres serwera; bez niego wszystkie trzy paczki mierzone na serwerze w pamięci.
        /// Z adresem paczka startowa idzie przez HTTP z prawdziwym serwerem.
        #[arg(long)]
        server: Option<String>,
        /// Katalog danych (scenariusz).
        #[arg(long, default_value = "data", env = "SZ_DATA")]
        data: PathBuf,
        /// Plik z wynikiem w JSON.
        #[arg(long)]
        out: Option<PathBuf>,
    },
    /// Wczytuje do serwera dane wyjściowe pokazu (potrzeby, pozycje aut, utrudnienia, komunikaty, magazyny, mesh).
    /// Nie tworzy zleceń i nie zatwierdza planu.
    Seed {
        /// Adres serwera.
        #[arg(long, default_value = "http://localhost:8080")]
        server: String,
        /// Plik danych (format sztafeta-dane-demo).
        #[arg(long, default_value = "data/scenario/dane-demo.json")]
        file: PathBuf,
        /// Katalog danych (scenariusz i graf).
        #[arg(long, default_value = "data", env = "SZ_DATA")]
        data: PathBuf,
        /// Najpierw wywołuje demo/reset (domyślnie wyłączone: tylko dodaje).
        #[arg(long)]
        reset: bool,
    },
    /// Zapisuje albo porównuje stan serwera (do sprawdzenia restartu).
    CheckState {
        #[arg(long, default_value = "http://localhost:8080")]
        server: String,
        /// Zapisz bieżący stan do pliku.
        #[arg(long, conflicts_with = "compare")]
        save: Option<PathBuf>,
        /// Porównaj bieżący stan z zapisanym (kod wyjścia ≠ 0 przy różnicach).
        #[arg(long)]
        compare: Option<PathBuf>,
        /// Porównuj tylko bez `rev` i `now_ms` (dosłownie wg spec); domyślnie pomijane są też
        /// `plan` i `forecasts[].series`, które z natury liczą się od nowa.
        #[arg(long)]
        strict: bool,
        /// Dodatkowe pola do pominięcia (ścieżka z kropkami, `x[]` = elementy tablicy).
        #[arg(long = "ignore")]
        ignore: Vec<String>,
    },
}

#[derive(Debug, Subcommand)]
enum ScenarioCmd {
    /// 14 kroków z spec 10 §4 (w tempie testu albo pokazu).
    Demo {
        /// Adres serwera.
        #[arg(long, default_value = "http://localhost:8080")]
        server: String,
        /// Niepowodzenie asercji kończy program kodem ≠ 0 (bez tego tylko ostrzeżenie).
        #[arg(long)]
        assert: bool,
        /// Tempo: `fast` bez odstępów, `demo` z odstępami 2 s. Z `--loop` domyślnie `demo`.
        #[arg(long, value_enum)]
        pace: Option<PaceArg>,
        /// Po zakończeniu woła demo/reset i zaczyna od nowa.
        #[arg(long)]
        r#loop: bool,
        /// Katalog danych (scenariusz i graf).
        #[arg(long, default_value = "data", env = "SZ_DATA")]
        data: PathBuf,
        /// Polecenie powłoki restartujące serwer w kroku 11 (np. `docker compose restart server`).
        /// Bez niego krok 11 jest raportowany jako niesprawdzony (robi go skrypt zewnętrzny).
        #[arg(long)]
        restart_cmd: Option<String>,
    },
}

fn main() -> Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "warn".into()))
        .init();
    let cli = Cli::parse();
    match cli.command {
        Cmd::Scenario { which: ScenarioCmd::Demo { server, assert, pace, r#loop, data, restart_cmd } } => {
            let pace = match pace {
                Some(PaceArg::Fast) => Pace::Fast,
                Some(PaceArg::Demo) => Pace::Demo,
                None if r#loop => Pace::Demo,
                None => Pace::Fast,
            };
            let ok = scenario::run(&Options { server, assert, pace, r#loop, data, restart_cmd })?;
            if !ok && assert {
                std::process::exit(1);
            }
            Ok(())
        }
        Cmd::Seed { server, file, data, reset } => {
            if !seed::run(&seed::Options { server, file, data, reset })? {
                std::process::exit(1);
            }
            Ok(())
        }
        Cmd::Measure { server, data, out } => {
            let sc = Scenario::load(&data.join("scenario/warszawa.json"))
                .with_context(|| format!("wczytanie scenariusza z {}", data.display()))?;
            let rows = measure::measure_all(&sc, server.as_deref())?;
            print!("{}", measure::table(&rows));
            if let Some(path) = out {
                std::fs::write(&path, serde_json::to_string_pretty(&rows)?).with_context(|| format!("zapis {}", path.display()))?;
                println!("Wynik zapisano do {}", path.display());
            }
            Ok(())
        }
        Cmd::CheckState { server, save, compare, strict, ignore } => {
            let panel = PanelClient::new(&server)?;
            // Po restarcie serwer chwilę wstaje: czekamy na `/v1/bootstrap`.
            panel.wait_until_up(std::time::Duration::from_secs(60))?;
            match (save, compare) {
                (Some(path), None) => {
                    let n = checkstate::save(&panel, &path)?;
                    println!("Zapisano stan serwera ({n} B) do {}", path.display());
                    Ok(())
                }
                (None, Some(path)) => {
                    let ign = checkstate::ignore_list(strict, &ignore);
                    println!("Porównanie stanu z {} (pominięte pola: {})", path.display(), ign.join(", "));
                    let diffs = checkstate::compare(&panel, &path, strict, &ignore)?;
                    if diffs.is_empty() {
                        println!("OK: stan identyczny");
                        Ok(())
                    } else {
                        for d in &diffs {
                            println!("  RÓŻNICA {d}");
                        }
                        bail!("stan różni się od zapisanego ({} różnic)", diffs.len())
                    }
                }
                _ => bail!("podaj dokładnie jedno z: --save <plik> albo --compare <plik>"),
            }
        }
    }
}
