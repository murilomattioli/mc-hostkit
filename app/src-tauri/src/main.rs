// MCHostKit: abre a Central (tools\central.ps1) e mostra ela numa janela própria.
// Fase 1: o backend continua em PowerShell e vai junto no instalador como recurso.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::io::{BufRead, BufReader, Read};
use std::os::windows::process::CommandExt;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::Mutex;

use tauri::{Manager, RunEvent, WebviewWindow};

const SEM_JANELA: u32 = 0x0800_0000; // CREATE_NO_WINDOW

struct Central(Mutex<Option<Child>>);

/// Tira o prefixo \\?\ que o Windows põe em caminhos longos; o PowerShell 5.1 não aceita.
fn caminho_simples(p: PathBuf) -> PathBuf {
    let s = p.to_string_lossy().to_string();
    PathBuf::from(s.strip_prefix(r"\\?\").unwrap_or(&s))
}

fn texto_js(s: &str) -> String {
    let mut r = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => r.push_str("\\\""),
            '\\' => r.push_str("\\\\"),
            '\n' => r.push_str("\\n"),
            '\r' => {}
            '<' => r.push_str("\\u003c"),
            _ => r.push(c),
        }
    }
    r.push('"');
    r
}

fn mostrar_erro(janela: &WebviewWindow, msg: &str) {
    let _ = janela.eval(&format!("window.mostrarErro && mostrarErro({})", texto_js(msg)));
}

fn iniciar_central(janela: WebviewWindow, pasta: PathBuf) -> Option<Child> {
    let script = pasta.join("tools").join("central.ps1");
    let filho = Command::new("powershell.exe")
        .args(["-NoProfile", "-ExecutionPolicy", "Bypass", "-File"])
        .arg(&script)
        .arg("-Imprimir")
        .current_dir(&pasta)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .creation_flags(SEM_JANELA)
        .spawn();

    let mut filho = match filho {
        Ok(f) => f,
        Err(e) => {
            mostrar_erro(&janela, &format!("Não deu para iniciar o PowerShell: {e}"));
            return None;
        }
    };

    let saida = filho.stdout.take();
    let mut erros = filho.stderr.take();
    std::thread::spawn(move || {
        let mut achou = false;
        if let Some(saida) = saida {
            for linha in BufReader::new(saida).lines().map_while(Result::ok) {
                if let Some(link) = linha.trim().strip_prefix("LINK ") {
                    if let Ok(url) = link.parse::<tauri::Url>() {
                        let _ = janela.navigate(url);
                        achou = true;
                    }
                }
            }
        }
        // A saída fechou: ou a Central já estava aberta (o script só imprimiu o link),
        // ou ela caiu. Sem link, mostra o motivo.
        if !achou {
            let mut txt = String::new();
            if let Some(e) = erros.as_mut() {
                let _ = e.read_to_string(&mut txt);
            }
            let txt: String = txt.lines().filter(|l| !l.trim().is_empty()).take(6).collect::<Vec<_>>().join("\n");
            mostrar_erro(&janela, if txt.is_empty() { "A Central fechou sem responder." } else { &txt });
        }
    });

    Some(filho)
}

fn main() {
    let app = tauri::Builder::default()
        .manage(Central(Mutex::new(None)))
        .setup(|app| {
            let janela = app.get_webview_window("main").expect("janela principal");
            let pasta = caminho_simples(app.path().resource_dir()?);
            let filho = iniciar_central(janela, pasta);
            *app.state::<Central>().0.lock().unwrap() = filho;
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("erro ao montar o app");

    app.run(|app, ev| {
        if let RunEvent::Exit = ev {
            // Fecha a Central que este app abriu. O servidor do Minecraft é outro processo e continua.
            if let Some(mut f) = app.state::<Central>().0.lock().unwrap().take() {
                let _ = f.kill();
            }
        }
    });
}
