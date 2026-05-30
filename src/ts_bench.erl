-module(ts_bench).

-export([run/0, run/1, measure_recovery/2, measure_recovery/3]).

-define(SPACE, bench_space).
-define(ITERATIONS, 200).

run() -> run(#{iterations => ?ITERATIONS}).

run(Opts) ->
    N = maps:get(iterations, Opts, ?ITERATIONS),
    ok = ts:start(),
    ok = ts:new(?SPACE),
    Out = avg_out(N),
    Rd = avg_rd(N),
    In = avg_in(N),
    io:format("~n=== Benchmark (N=~p) ===~n", [N]),
    io:format("  out avg : ~.3f ms~n", [Out]),
    io:format("  rd  avg : ~.3f ms~n", [Rd]),
    io:format("  in  avg : ~.3f ms~n", [In]),
    #{out_ms => Out, rd_ms => Rd, in_ms => In}.

avg_out(N) ->
    average([time_one(fun() -> ts:out(?SPACE, {work, I}) end) || I <- lists:seq(1, N)]).

avg_rd(N) ->
    average([time_one(fun() -> ts:rd(?SPACE, {work, '_'}) end) || _ <- lists:seq(1, N)]).

avg_in(N) ->
    average([time_one(fun() -> ts:in(?SPACE, {work, '_'}) end) || _ <- lists:seq(1, N)]).

time_one(Fun) ->
    {T, _} = timer:tc(Fun),
    T / 1000.0.

average([]) -> 0.0;
average(L) -> lists:sum(L) / length(L).

measure_recovery(Space, Node) ->
    case recovery_pattern(Space) of
        {error, Reason} -> {error, Reason};
        Pattern -> measure_recovery(Space, Node, Pattern)
    end.

measure_recovery(Space, Node, Pattern) when is_tuple(Pattern) ->
    {Time, Result} = timer:tc(fun() ->
        case ts:addNode(Space, Node) of
            ok ->
                case rpc:call(Node, ts, rd, [Space, Pattern, 5000]) of
                    {ok, _} -> ok;
                    Err -> Err
                end;
            Err -> Err
        end
    end),
    case Result of
        ok -> {ok, Time / 1000.0};
        Err -> {error, Err}
    end.

recovery_pattern(Space) ->
    case mnesia:transaction(fun() ->
        mnesia:foldl(
            fun({_, _, Tuple}, none) -> {found, wildcard_pattern(Tuple)};
               (_, Acc) -> Acc
            end,
            none,
            Space
        )
    end) of
        {atomic, {found, Pattern}} -> Pattern;
        {atomic, none} -> {error, {no_tuples, Space}};
        {aborted, Reason} -> {error, Reason}
    end.

wildcard_pattern(Tuple) ->
    list_to_tuple(lists:duplicate(tuple_size(Tuple), '_')).