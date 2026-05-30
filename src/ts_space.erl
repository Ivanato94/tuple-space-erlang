-module(ts_space).

-behaviour(gen_server).

-export([start_link/1]).
-export([out/2, take/2, read/2, await/4]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2]).

-record(state, {space :: atom()}).

start_link(SpaceName) when is_atom(SpaceName) ->
    gen_server:start_link({local, SpaceName}, ?MODULE, SpaceName, []).

out(Space, Tuple) -> call(Space, {out, Tuple}).
read(Space, Pattern) -> call(Space, {read, Pattern}).
take(Space, Pattern) -> call(Space, {take, Pattern}).

await(Space, Pattern, Timeout, Mode) when Mode =:= read; Mode =:= take ->
    case ensure_subscribe(Space) of
        ok -> await_loop(Space, Pattern, Timeout, Mode);
        {error, Reason} -> {error, Reason}
    end.

init(SpaceName) -> {ok, #state{space = SpaceName}}.

handle_call({out, Tuple}, _From, State = #state{space = Space}) ->
    {reply, do_out(Space, Tuple), State};
handle_call({read, Pattern}, _From, State = #state{space = Space}) ->
    {reply, do_read(Space, Pattern), State};
handle_call({take, Pattern}, _From, State = #state{space = Space}) ->
    {reply, do_take(Space, Pattern), State};
handle_call(_Req, _From, State) ->
    {reply, {error, bad_request}, State}.

handle_cast(_Msg, State) -> {noreply, State}.
handle_info(_Info, State) -> {noreply, State}.
terminate(_Reason, _State) -> ok.

call(Space, Msg) ->
    case whereis(Space) of
        undefined -> {error, {no_space, Space}};
        Pid -> gen_server:call(Pid, Msg)
    end.

do_out(Space, Tuple) ->
    case ts_match:flat_tuple(Tuple) of
        false -> {error, not_flat};
        true ->
            Key = tuple_size(Tuple),
            case mnesia:transaction(fun() -> mnesia:write({Space, Key, Tuple}) end) of
                {atomic, _} -> ok;
                {aborted, Reason} -> {error, Reason}
            end
    end.

do_read(Space, Pattern) ->
    case find_match(Space, Pattern) of
        {ok, Tuple} -> {ok, Tuple};
        not_found -> {error, no_match}
    end.

do_take(Space, Pattern) ->
    case take_match(Space, Pattern) of
        {ok, Tuple} -> {ok, Tuple};
        not_found -> {error, no_match}
    end.

filter_matches(Space, Pattern) ->
    Size = tuple_size(Pattern),
    lists:filter(
        fun({_, _, T}) -> ts_match:matches(Pattern, T) end,
        mnesia:read({Space, Size})
    ).

find_match(Space, Pattern) ->
    case mnesia:transaction(fun() -> filter_matches(Space, Pattern) end) of
        {atomic, [{_, _, T} | _]} -> {ok, T};
        {atomic, []} -> not_found;
        {aborted, _} -> not_found
    end.

take_match(Space, Pattern) ->
    Size = tuple_size(Pattern),
    case mnesia:transaction(fun() ->
        case filter_matches(Space, Pattern) of
            [{_, _, T} | _] ->
                mnesia:delete_object({Space, Size, T}),
                {found, T};
            [] -> none
        end
    end) of
        {atomic, {found, T}} -> {ok, T};
        {atomic, none} -> not_found;
        {aborted, _} -> not_found
    end.

ensure_subscribe(Space) ->
    case mnesia:subscribe({table, Space, simple}) of
        {error, Reason} -> {error, Reason};
        _ -> ok
    end.

await_loop(Space, Pattern, Timeout, Mode) ->
    Size = tuple_size(Pattern),
    receive
        {mnesia_table_event, {write, {Space, Size, Tuple}, _}} ->
            case ts_match:matches(Pattern, Tuple) of
                true -> await_matched(Space, Pattern, Timeout, Mode, Tuple);
                false -> await_loop(Space, Pattern, Timeout, Mode)
            end;
        {mnesia_table_event, _} ->
            await_loop(Space, Pattern, Timeout, Mode)
    after timeout_value(Timeout) ->
        mnesia:unsubscribe({table, Space, simple}),
        {err, timeout}
    end.

await_matched(Space, _Pattern, _Timeout, read, Tuple) ->
    mnesia:unsubscribe({table, Space, simple}),
    {ok, Tuple};
await_matched(Space, Pattern, Timeout, take, _Tuple) ->
    case take_match(Space, Pattern) of
        {ok, T} ->
            mnesia:unsubscribe({table, Space, simple}),
            {ok, T};
        not_found ->
            await_loop(Space, Pattern, Timeout, take)
    end.

timeout_value(infinity) -> infinity;
timeout_value(T) when is_integer(T), T >= 0 -> T.
