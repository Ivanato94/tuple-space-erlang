-module(ts).

-export([start/0, stop/0]).
-export([new/1, out/2, in/2, in/3, rd/2, rd/3]).
-export([addNode/2, removeNode/2, nodes/1]).

-export_type([space/0, result/0, t_result/1]).

-type space() :: atom().
-type result() :: ok | {error, term()}.
-type t_result(Res) :: {ok, Res} | {err, timeout} | {error, term()}.

start() ->
    case application:ensure_all_started(tuple_space) of
        {ok, _} -> ok;
        {error, Reason} -> {error, Reason}
    end.

stop() ->
    _ = application:stop(tuple_space),
    ok.

new(Name) when is_atom(Name) ->
    ts_registry:create_space(Name).

out(Space, Tuple) when is_atom(Space), is_tuple(Tuple) ->
    ts_space:out(Space, Tuple).

in(Space, Pattern) when is_atom(Space), is_tuple(Pattern) ->
    in(Space, Pattern, infinity).

rd(Space, Pattern) when is_atom(Space), is_tuple(Pattern) ->
    rd(Space, Pattern, infinity).

in(Space, Pattern, Timeout)
    when is_atom(Space), is_tuple(Pattern),
         Timeout =:= infinity orelse (is_integer(Timeout) andalso Timeout >= 0) ->
    op(Space, Pattern, Timeout, take).

rd(Space, Pattern, Timeout)
    when is_atom(Space), is_tuple(Pattern),
         Timeout =:= infinity orelse (is_integer(Timeout) andalso Timeout >= 0) ->
    op(Space, Pattern, Timeout, read).

addNode(Space, Node) when is_atom(Space), is_atom(Node) ->
    ts_registry:add_node(Space, Node).

removeNode(Space, Node) when is_atom(Space), is_atom(Node) ->
    ts_registry:remove_node(Space, Node).

nodes(Space) when is_atom(Space) ->
    ts_registry:list_nodes(Space).

op(Space, Pattern, Timeout, take) ->
    case ts_space:take(Space, Pattern) of
        {ok, Tuple} -> {ok, Tuple};
        {error, no_match} -> ts_space:await(Space, Pattern, Timeout, take);
        {error, Reason} -> {error, Reason}
    end;
op(Space, Pattern, Timeout, read) ->
    case ts_space:read(Space, Pattern) of
        {ok, Tuple} -> {ok, Tuple};
        {error, no_match} -> ts_space:await(Space, Pattern, Timeout, read);
        {error, Reason} -> {error, Reason}
    end.
