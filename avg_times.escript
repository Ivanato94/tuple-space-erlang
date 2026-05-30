#!/usr/bin/env escript
%%! -pa ebin -pa test
-mode(compile).

-define(DEFAULT_ITERATIONS, 200).
-define(DEFAULT_RECOVERY_RUNS, 10).

main(Args) ->
    case lists:member("--help", Args) orelse lists:member("-h", Args) of
        true ->
            print_help();
        false ->
            run_benchmark(Args)
    end.

run_benchmark(Args) ->
    Iterations = get_int_opt("--iterations", Args, ?DEFAULT_ITERATIONS),
    RecoveryRuns = get_int_opt("--recovery-runs", Args, ?DEFAULT_RECOVERY_RUNS),
    io:format("Avvio benchmark...~n", []),
    io:format("Preparazione ambiente e compilazione moduli...~n", []),
    ok = ensure_ebin_dir(),
    ok = ensure_tuple_space_app_file(),
    ok = ensure_src_modules_compiled(),
    code:add_pathz("_build/default/lib/tuple_space/ebin"),
    code:add_pathz("ebin"),
    code:add_pathz("test"),
    ensure_module_available(test_helper, "test/test_helper.erl"),
    ensure_module_available(ts, "src/ts.erl"),
    ensure_module_available(ts_bench, "src/ts_bench.erl"),
    ok = ensure_epmd(),
    ok = test_helper:ensure_distribution(),
    io:format("Ambiente pronto.~n", []),

    io:format("Pulizia file Mnesia residui da run precedenti...~n", []),
    cleanup_mnesia_files(),

    io:format("Misure in/rd/out (~p iterazioni)...~n", [Iterations]),
    Bench = run_main_bench(Iterations),
    OutMs = maps:get(out_ms, Bench),
    RdMs = maps:get(rd_ms, Bench),
    InMs = maps:get(in_ms, Bench),
    io:format("Misure in/rd/out completate.~n", []),

    io:format("Misure di recovery (~p run, ognuno avvia uno slave)...~n", [RecoveryRuns]),
    RecoveryTimes =
        [begin
             io:format("  recovery run ~p/~p...~n", [I, RecoveryRuns]),
             one_recovery_run(I)
         end || I <- lists:seq(1, RecoveryRuns)],
    ValidRecovery = [T || T <- RecoveryTimes, is_number(T), T >= 0.0],
    RecoveryAvg =
        case ValidRecovery of
            [] -> -1.0;
            _ -> lists:sum(ValidRecovery) / length(ValidRecovery)
        end,

    io:format("~n=== Avg Times Report ===~n", []),
    io:format("iterations      : ~p~n", [Iterations]),
    io:format("recovery runs   : ~p~n", [RecoveryRuns]),
    io:format("out avg         : ~.3f ms~n", [OutMs]),
    io:format("rd avg          : ~.3f ms~n", [RdMs]),
    io:format("in avg          : ~.3f ms~n", [InMs]),
    case RecoveryAvg >= 0.0 of
        true -> io:format("node recover avg: ~.3f ms~n", [RecoveryAvg]);
        false -> io:format("node recover avg: n/a (all recovery runs failed)~n", [])
    end,
    ok.

one_recovery_run(I) ->
    Space =
        list_to_atom(
            "bench_rec_" ++ integer_to_list(I) ++ "_" ++
            integer_to_list(erlang:unique_integer([positive]))
        ),
    ok = ts:new(Space),
    populate_space(Space, 100, I),
    Slave = test_helper:start_slave(),
    case is_atom(Slave) of
        true ->
            Result =
                case ts_bench:measure_recovery(Space, Slave) of
                    {ok, Ms} when is_number(Ms), Ms >= 0.0 -> Ms;
                    _ -> -1.0
                end,
            test_helper:stop_slave(Slave),
            Result;
        false ->
            -1.0
    end.

populate_space(Space, N, RunId) ->
    lists:foreach(
        fun(K) -> ok = ts:out(Space, {data, RunId, K, payload}) end,
        lists:seq(1, N)
    ).

ensure_epmd() ->
    EpmdCmd = epmd_executable(),
    io:format("  [epmd] eseguibile usato: ~s~n", [EpmdCmd]),
    StartOut = os:cmd("\"" ++ EpmdCmd ++ "\" -daemon"),
    case string:trim(StartOut) of
        "" -> io:format("  [epmd] avviato (nessun output)~n", []);
        Msg -> io:format("  [epmd] output avvio: ~s~n", [Msg])
    end,
    timer:sleep(500),
    Names = os:cmd("\"" ++ EpmdCmd ++ "\" -names"),
    io:format("  [epmd] verifica -names: ~s~n", [string:trim(Names)]),
    ok.

epmd_executable() ->
    case os:find_executable("epmd") of
        false ->
            Root = code:root_dir(),
            Pattern = filename:join([Root, "erts-*", "bin", "epmd*"]),
            case filelib:wildcard(Pattern) of
                [Path | _] -> Path;
                [] -> "epmd"
            end;
        Path ->
            Path
    end.

get_int_opt(Name, Args, Default) ->
    case lists:dropwhile(fun(A) -> A =/= Name end, Args) of
        [_Name, Value | _] ->
            try list_to_integer(Value) of
                N when N > 0 -> N;
                _ -> Default
            catch
                _:_ -> Default
            end;
        _ ->
            Default
    end.

print_help() ->
    io:format("Usage: escript avg_times.escript [--iterations N] [--recovery-runs N]~n", []),
    io:format("Defaults: --iterations ~p --recovery-runs ~p~n", [?DEFAULT_ITERATIONS, ?DEFAULT_RECOVERY_RUNS]).

run_main_bench(Iterations) ->
    try ts_bench:run(#{iterations => Iterations}) of
        Bench -> Bench
    catch
        error:{badmatch, {error, {tuple_space, {{shutdown, {failed_to_start_child, ts_registry, {error, {already_exists, schema, _Node, disc_copies}}}}, _}}}} ->
            cleanup_mnesia_files(),
            ts_bench:run(#{iterations => Iterations})
    end.

ensure_module_available(Module, SourcePath) ->
    case code:which(Module) of
        NonExisting when NonExisting =:= non_existing ->
            case compile:file(SourcePath, [report, {outdir, "ebin"}]) of
                {ok, Module} ->
                    code:add_pathz("ebin"),
                    ok;
                {ok, Module, _Warnings} ->
                    code:add_pathz("ebin"),
                    ok;
                Error ->
                    erlang:error({cannot_compile_module, Module, Error})
            end;
        _ ->
            ok
    end.

ensure_ebin_dir() ->
    case filelib:ensure_dir("ebin/.keep") of
        ok -> ok;
        {error, Reason} -> erlang:error({cannot_prepare_ebin, Reason})
    end.

ensure_tuple_space_app_file() ->
    case file:read_file_info("ebin/tuple_space.app") of
        {ok, _Info} ->
            ok;
        _ ->
            case file:copy("src/tuple_space.app.src", "ebin/tuple_space.app") of
                {ok, _Bytes} -> ok;
                {error, Reason} -> erlang:error({cannot_prepare_app_file, Reason})
            end
    end.

ensure_src_modules_compiled() ->
    SrcFiles = filelib:wildcard("src/*.erl"),
    lists:foreach(
        fun(Src) ->
            case compile:file(Src, [report, {outdir, "ebin"}]) of
                {ok, _Mod} -> ok;
                {ok, _Mod, _Warnings} -> ok;
                Error -> erlang:error({cannot_compile_source, Src, Error})
            end
        end,
        SrcFiles
    ),
    ok.

cleanup_mnesia_files() ->
    lists:foreach(fun delete_path/1, filelib:wildcard("Mnesia*")),
    ok.

delete_path(Path) ->
    case filelib:is_dir(Path) of
        true ->
            delete_dir_recursive(Path);
        false ->
            _ = file:delete(Path),
            ok
    end.

delete_dir_recursive(Dir) ->
    case file:list_dir(Dir) of
        {ok, Entries} ->
            lists:foreach(
                fun(Entry) ->
                    Full = filename:join(Dir, Entry),
                    case filelib:is_dir(Full) of
                        true -> delete_dir_recursive(Full);
                        false -> _ = file:delete(Full), ok
                    end
                end,
                Entries
            ),
            _ = file:del_dir(Dir),
            ok;
        _ ->
            ok
    end.
