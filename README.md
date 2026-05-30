# Tuple Space

Spazio di tuple distribuito scritto in Erlang/OTP.
Le operazioni principali sono `out` (scrittura), `rd` (lettura senza rimozione) e `in` (lettura con rimozione).

Questo progetto supporta più nodi con replica Mnesia e operazioni bloccanti con timeout.

## Requisiti

- Erlang/OTP 24+
- [rebar3](https://www.rebar3.org/) (per i test)
- Windows: PowerShell
- Linux/macOS: Make

## Installazione e compilazione

### Windows

```powershell
cd tuple
.\install.ps1 compile
```

### Linux/macOS

```bash
make compile
```

## Avvio rapido (singolo nodo)

```bash
erl -pa ebin -name local@127.0.0.1 -setcookie tuple_cookie
```

```erlang
ts:start().
ts:new(esempio).
ts:out(esempio, {x, 1}).
ts:rd(esempio, {x, '_'}).   %% {ok,{x,1}} (non rimuove)
ts:in(esempio, {x, '_'}).   %% {ok,{x,1}} (rimuove)
ts:in(esempio, {z, '_'}, 1000). %% {err,timeout}
```

## API

| Funzione | Descrizione |
|----------|-------------|
| `start/0` | Avvia l'applicazione |
| `stop/0` | Ferma l'applicazione |
| `new(Name)` | Crea un nuovo spazio di tuple |
| `out(TS, Tuple)` | Inserisce una tupla |
| `in(TS, Pattern)` | Legge e rimuove una tupla (bloccante) |
| `rd(TS, Pattern)` | Legge una tupla senza rimuoverla (bloccante) |
| `in(TS, Pattern, Timeout)` | Versione con timeout (`{err,timeout}`) |
| `rd(TS, Pattern, Timeout)` | Versione con timeout (`{err,timeout}`) |
| `addNode(TS, Node)` | Aggiunge un nodo allo spazio |
| `removeNode(TS, Node)` | Rimuove un nodo dallo spazio |
| `nodes(TS)` | Elenca i nodi membri dello spazio |

Pattern supportati: tuple piatte con wildcard `'_'`.

## Esempio distribuito (2 nodi)

Avvia due shell Erlang:

```bash
erl -pa ebin -name nodo1@127.0.0.1 -setcookie tuple_cookie
erl -pa ebin -name nodo2@127.0.0.1 -setcookie tuple_cookie
```

Connessione dei nodi e avvio dell'applicazione:

```erlang
%% su nodo1
net_adm:ping('nodo2@127.0.0.1'). %% deve restituire pong
ts:start().

%% su nodo2
net_adm:ping('nodo1@127.0.0.1'). %% deve restituire pong
ts:start().
```

Sul nodo 1:

```erlang
ts:new(condiviso).
ts:out(condiviso, {msg, ciao}).
ts:addNode(condiviso, 'nodo2@127.0.0.1').
```

Sul nodo 2:

```erlang
ts:rd(condiviso, {msg, '_'}).
```

## Test

```bash
rebar3 ct
```

Benchmark:

```erlang
ts_bench:run().
```

## Risoluzione dei problemi

- `pang`: verifica cookie, nome nodo e uso di `127.0.0.1`
- `{error,{no_such_space,...}}`: esegui `ts:stop().`, poi `ping`, poi `ts:start().`
- Se lo schema Mnesia è corrotto: chiudi le shell, elimina `Mnesia*`, ricompila

## Struttura del progetto

- `src/` codice sorgente
- `test/` test
- `install.ps1` build su Windows
- `Makefile` build su Linux/macOS

Da non includere nel repository: `ebin/`, `_build/`, `Mnesia*/`, `erl_crash.dump`.

