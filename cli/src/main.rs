use clap::{CommandFactory, Parser};
use ear::cli::{Cli, Commands, ExtensionCommands};
use ear::commands;
use ear::emit::emit_json;
use serde_json::json;
use std::process;

fn main() {
    let cli = Cli::parse();
    let as_json = cli.json;

    if cli.version {
        if as_json {
            emit_json(ear::version_json());
        } else {
            println!("{}", ear::version_line());
        }
        return;
    }

    let Some(command) = cli.command else {
        let _ = Cli::command().print_help();
        eprintln!();
        process::exit(2);
    };

    let res = match command {
        Commands::Parse(args) => commands::parse::run(&args, as_json),
        Commands::Captions(args) => commands::captions::run(&args, as_json),
        Commands::Download(args) => commands::download::run(&args, as_json),
        Commands::Discover(args) => commands::discover::run(&args, as_json),
        Commands::Serve(args) => commands::serve::run(&args, as_json),
        Commands::Cast(args) => commands::cast::run(&args, as_json),
        Commands::Doctor(args) => commands::doctor::run(&args, as_json),
        Commands::Extension { command } => {
            commands::extension::run(command.unwrap_or(ExtensionCommands::Status), as_json)
        }
        Commands::Open(args) => commands::open::run(&args, as_json),
        Commands::Completion { command } => commands::completion::run(command, as_json),
        Commands::InstallCli => commands::install_cli::run(),
        Commands::Upgrade(args) => commands::upgrade::run(&args, as_json),
        Commands::Storage(args) => commands::storage::run(&args, as_json),
        Commands::Probe(args) => commands::probe::run(&args, as_json),
        Commands::NativeHost { .. } => commands::native_host::run(),
    };

    if let Err(err) = res {
        if as_json {
            emit_json(json!({
                "v": 1,
                "type": "error",
                "message": err
            }));
        } else {
            eprintln!("Error: {err}");
        }
        process::exit(1);
    }
}
