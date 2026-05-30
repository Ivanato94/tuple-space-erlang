-module(test_helper).

-export([ensure_distribution/0, start_slave/0, stop_slave/1, rpc_call/4]).

-define(COOKIE, tuple_cookie).
-define(HOST, "127.0.0.1").
-define(CT_NODE, 'ts_ct@127.0.0.1').

ensure_distribution() ->
    case node() of
        nonode@nohost ->
            {ok, _} = net_kernel:start([?CT_NODE, longnames]),
            true = erlang:set_cookie(node(), ?COOKIE),
            ok;
        ?CT_NODE ->
            ok;
        _ ->
            ok
    end.

start_slave() ->
    ok = ensure_distribution(),
    Id = integer_to_list(erlang:unique_integer([positive])),
    Short = list_to_atom("ts_slave_" ++ Id),
    Args = " -setcookie " ++ atom_to_list(?COOKIE),
    try
        case slave:start_link(?HOST, Short, Args) of
            {ok, Node} ->
                true = erlang:set_cookie(Node, ?COOKIE),
                ready_slave(Node);
            {error, {already_running, Node}} ->
                stop_slave(Node),
                start_slave();
            {error, Reason} ->
                {skip, {slave_start_failed, Reason}}
        end
    catch
        error:{not_alive, _} -> {skip, slave_not_alive};
        exit:{not_alive, _} -> {skip, slave_not_alive}
    end.

ready_slave(Node) ->
    case net_adm:ping(Node) of
        pong ->
            ok = rpc:call(Node, code, add_paths, [code:get_path()]),
            case rpc:call(Node, ts, start, [], 10000) of
                ok -> Node;
                {error, Reason} ->
                    stop_slave(Node),
                    {skip, {ts_start_failed, Reason}};
                {badrpc, Reason} ->
                    stop_slave(Node),
                    {skip, {badrpc, Reason}}
            end;
        Other ->
            stop_slave(Node),
            {skip, {slave_ping_failed, Other}}
    end.

stop_slave(Node) when is_atom(Node), Node =/= node() ->
    _ = catch rpc:call(Node, ts, stop, []),
    catch slave:stop(Node),
    ok;
stop_slave(_) ->
    ok.

rpc_call(Node, Mod, Fun, Args) ->
    rpc:call(Node, Mod, Fun, Args).
