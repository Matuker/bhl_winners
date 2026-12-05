//! sz-sim — symulowane telefony i scenariusz demo (spec 10, 11). Własność paczki R8.
//!
//! Szkielet S1: tylko CLI; podkomendy są stubami.

use clap::{Parser, Subcommand};

#[derive(Debug, Parser)]
#[command(name = "sz-sim", version, about = "Symulator telefonów SZTAFETA")]
struct Cli {
    #[command(subcommand)]
    command: Cmd,
}

#[derive(Debug, Subcommand)]
enum Cmd {
    /// Odtwarza scenariusz demo na symulowanych telefonach.
    Scenario {
        /// Adres serwera.
        #[arg(long, default_value = "http://localhost:8080")]
        server: String,
        /// Odtwarzaj w pętli.
        #[arg(long)]
        r#loop: bool,
    },
    /// Mierzy rozmiary i oszczędność kompresji na scenariuszu.
    Measure {
        /// Adres serwera.
        #[arg(long, default_value = "http://localhost:8080")]
        server: String,
    },
}

fn main() -> anyhow::Result<()> {
    let cli = Cli::parse();
    match cli.command {
        Cmd::Scenario { .. } => todo!("R8: scenariusz demo"),
        Cmd::Measure { .. } => todo!("R8: pomiar rozmiarów"),
    }
}
