use ear::commands;
use ear::emit::emit_json;
use serde_json::json;
use std::env;
use std::process;

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let Some(sub) = args.first().map(|s| s.as_str()) else {
        eprintln!("Usage: ear <parse|captions|download|open|discover|doctor|storage|probe|serve|extension|native-host|install-cli> [args...]");
        eprintln!("Run `ear --version` to inspect protocol schema version.");
        process::exit(1);
    };

    let res = match sub {
        "--version" | "-v" | "version" => {
            if ear::is_dev_build() {
                println!("ear {} [DEV] (schema v1)", env!("CARGO_PKG_VERSION"));
            } else {
                println!("ear {} (schema v1)", env!("CARGO_PKG_VERSION"));
            }
            return;
        }
        "parse" => {
            let input = args.get(1).map(|s| s.as_str()).unwrap_or("");
            commands::parse::run(input)
        }
        "captions" => commands::captions::run(&args[1..]),
        "download" => commands::download::run(&args[1..]),
        "discover" => commands::discover::run(&args[1..]),
        "serve" => commands::serve::run(&args[1..]),
        "doctor" | "check" => commands::doctor::run(&args[1..]),
        "storage" => commands::storage::run(&args[1..]),
        "probe" => commands::probe::run(&args[1..]),
        "extension" | "ext" => commands::extension::run(&args[1..]),
        "install-cli" => commands::install_cli::run(&args[1..]),
        "native-host" => commands::native_host::run(&args[1..]),
        "open" | "files" | "file" | "reveal" => {
            let target = if args.len() > 1 {
                args[1..].join(" ")
            } else {
                String::new()
            };
            commands::open::run(&target)
        }
        _ => Err(format!("Unknown subcommand: {sub}")),
    };

    if let Err(err) = res {
        if sub == "doctor" || sub == "check" {
            if args.iter().any(|a| a == "--json") {
                emit_json(json!({
                    "v": 1,
                    "type": "error",
                    "message": err
                }));
            }
            process::exit(1);
        }
        emit_json(json!({
            "v": 1,
            "type": "error",
            "message": err
        }));
        process::exit(1);
    }
}
