# BreakDumper

Modern iOS Objective-C runtime dumper. Enumerates every class live in the
current process, reconstructs headers the way `class-dump` does, and exports
JSON or a `.h` bundle. Ships a Frida sidecar for dumping *other* processes
(SpringBoard, system daemons, any app) independent of iOS version.

> Runtime ABI is stable since ObjC 2.0 — the dumper works on any iOS build,
> including 17.x / 18.x / 26.x / 27.x. Only kernel exploits are version-bound.

## Features

- Full class scan via `objc_getClassList` (launch-safe summaries)
- Deep member search across selectors, ivars, properties and protocols,
  streaming one class at a time with flat memory
- Per class: superclass chain, protocols, ivars (+ offsets), properties,
  instance + class methods with reconstructed signatures and IMP addresses
- Framework grouping by Mach-O image (`class_getImageName`)
- System vs user class filter
- Live search across classes and frameworks
- Header generation (`.h`) per class, shareable
- Full snapshot export to JSON Lines (one class per line, flat memory) with
  device + OS metadata included
- Frida script to dump any process on a jailbroken device
- Crash forensics: stage-by-stage `boot.log` in Documents, uncaught-exception
  handler, signal handlers (SIGSEGV / SIGBUS / SIGABRT / SIGILL / SIGFPE),
  readable in-app under **Stats → Diagnostics → Diagnostic log**

## Screens

| Tab | What |
|-----|------|
| Frameworks | Classes grouped by the dylib/framework they live in |
| Classes | Flat searchable list, system/user marked |
| Members | Deep search over selectors, ivars, properties, protocols |
| Stats | Counts, device info, filter toggle, JSON + header export, diagnostics |

## Build

Requirements: Xcode 16+, iOS 16.0+ device or simulator.

```bash
open BreakDumper.xcodeproj
# set your Team under Signing & Capabilities, pick a device, Run
```

The project uses a file-system-synchronized group, so any file you drop under
`BreakDumper/` is compiled automatically — no manual target membership.

## Diagnóstico de fechamento no launch

O app grava cada estágio em `Documents/boot.log` **antes** de fazer qualquer
trabalho pesado. Se ele fechar, o arquivo sobrevive:

1. Abra o app (mesmo que feche).
2. Reabra — **Stats → Diagnostics → Diagnostic log**.
3. Toque em **Share log** e envie o texto.

A última linha antes do fim diz exatamente onde parou: `APP init`,
`WINDOW appeared`, `CONTENT task`, `LAUNCH task fired`, `SCAN dispatched`,
`SCAN objc_getClassList count=…`, `SCAN progress N/M | Classe`, `SCAN done`.
Se parar em `SCAN progress`, é uma classe específica; se parar antes, é
instalação/assinatura.

**Runtime probe** (Stats → Runtime probe) lê `objc_getClassList` direto, sem
filtro nem modelo. Mostra a contagem crua, a contagem devolvida, quantas
classes têm imagem e os primeiros nomes. Se o probe der milhares e a lista
estiver vazia, o defeito está no pipeline de resumos; se o probe der zero, o
processo não tem registro Objective-C e o problema é instalação/assinatura.
**Force rescan** ignora o flag de auto-scan e refaz a varredura na hora.

**Scan on launch** (Stats → Filter) pode ser desligado no device sem rebuild.
Com ele off, o app abre com lista vazia e o scan roda só quando você toca em
**Rescan runtime** — útil para isolar se o fechamento vem do scan.

## Entitlements (SideStore / anisette)

`BreakDumper/BreakDumper.entitlements` declara
`com.apple.developer.kernel.increased-memory-limit` e
`com.apple.developer.kernel.extended-virtual-addressing`, mas **não está
ligado no target**: entitlement de desenvolvedor sem conta Developer faz o
hoje assinado falhar na inicialização. O passo a passo para habilitar manualmente
no SideStore + anisette server está em `tools/sidestore/README.md`. O scan
lazy já mantém o app de pé sem eles.

## Frida sidecar

```bash
pip install frida-tools
frida -U -f com.apple.springboard -l tools/frida/objcdump.js --no-pause
# or target a running process:
frida -U -n SpringBoard -l tools/frida/objcdump.js
```

Output: `/tmp/breakdumper_<process>_<timestamp>.json` on the device — pull it
with `frida -U -n <proc> -- ...` or `idevicepull`.

Filter inside a process:

```bash
FRIDA_DUMP_FILTER=SpringBoard frida -U -n SpringBoard -l tools/frida/objcdump.js
```

## Structure

```
BreakDumper/
  BreakDumperApp.swift          app entry
  Models/
    ObjCModels.swift            codable data model
    BootLogger.swift            boot.log + signal/exception handlers
    ObjCTypeParser.swift        type encoding -> C type / signatures
    RuntimeScanner.swift        runtime enumeration + framework grouping
    HeaderGenerator.swift       .h generation
    Exporter.swift              JSON snapshot + device info
    DumpStore.swift             observable state
  Views/
    ContentView.swift           tabs, framework list, class list
    ClassListView.swift           per-framework list
    ClassDetailView.swift       per-class detail + sections
    MemberSearchView.swift      deep member search (selectors/ivars/props)
    HeaderView.swift            header preview + share
    StatsView.swift             stats + export + diagnostics
    DiagnosticsView.swift       on-device boot.log reader
    ActivityView.swift          share sheet bridge
  Assets.xcassets/
tools/frida/objcdump.js         remote process dumper
```

## Notes

- The app sees only its own process runtime. To read other processes' classes
  you need Frida or an injected dylib on a jailbroken device.
- IMPs in the dump are informational; calling them requires the ASLR slide
  (`_dyld_get_image_vmaddr_slide`).
- Header generation covers the common Foundation/UIKit/private-framework
  encodings; exotic C++ or variadic types fall back to `id`.

## License

MIT — see `LICENSE`.
